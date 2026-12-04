part of 'weekly_report_page.dart';

typedef _CalendarCopy = ({
  String title,
  String quarter,
  String streak,
  String goals,
});

_CalendarCopy _calendarCopy(BuildContext context) {
  const translated = <String, (String, String, String, String)>{
    'ar': (
      'ملخص الفترة',
      'ربع سنوي',
      'أطول استمرارية',
      'سجل تغييرات الأهداف غير متاح',
    ),
    'bn': (
      'সময়কালের সারাংশ',
      'ত্রৈমাসিক',
      'দীর্ঘতম ধারাবাহিকতা',
      'লক্ষ্য পরিবর্তনের ইতিহাস নেই',
    ),
    'de': (
      'Zeitraumübersicht',
      'Quartal',
      'Längste Serie',
      'Keine Zieländerungshistorie verfügbar',
    ),
    'en': (
      'Period summary',
      'Quarterly',
      'Longest streak',
      'Goal change history unavailable',
    ),
    'es': (
      'Resumen del periodo',
      'Trimestral',
      'Racha más larga',
      'Historial de cambios de metas no disponible',
    ),
    'fa': (
      'خلاصه دوره',
      'فصلی',
      'طولانی‌ترین تداوم',
      'تاریخچه تغییر هدف در دسترس نیست',
    ),
    'fr': (
      'Résumé de la période',
      'Trimestriel',
      'Plus longue série',
      'Historique des changements d’objectifs indisponible',
    ),
    'hi': (
      'अवधि का सारांश',
      'तिमाही',
      'सबसे लंबी शृंखला',
      'लक्ष्य बदलने का इतिहास उपलब्ध नहीं है',
    ),
    'id': (
      'Ringkasan periode',
      'Triwulanan',
      'Rentang terpanjang',
      'Riwayat perubahan target tidak tersedia',
    ),
    'it': (
      'Riepilogo del periodo',
      'Trimestrale',
      'Serie più lunga',
      'Cronologia delle modifiche agli obiettivi non disponibile',
    ),
    'ja': ('期間の概要', '四半期', '最長の連続記録', '目標の変更履歴はありません'),
    'ko': ('기간 요약', '분기별', '최장 연속 기록', '목표 변경 기록 없음'),
    'ms': (
      'Ringkasan tempoh',
      'Suku tahunan',
      'Rekod berturut-turut terpanjang',
      'Sejarah perubahan sasaran tidak tersedia',
    ),
    'nl': (
      'Periodeoverzicht',
      'Per kwartaal',
      'Langste reeks',
      'Geschiedenis van doelwijzigingen niet beschikbaar',
    ),
    'pl': (
      'Podsumowanie okresu',
      'Kwartalnie',
      'Najdłuższa seria',
      'Historia zmian celów jest niedostępna',
    ),
    'pt-BR': (
      'Resumo do período',
      'Trimestral',
      'Maior sequência',
      'Histórico de alterações de metas indisponível',
    ),
    'pt-PT': (
      'Resumo do período',
      'Trimestral',
      'Maior sequência',
      'Histórico de alterações de objetivos indisponível',
    ),
    'ru': (
      'Сводка за период',
      'За квартал',
      'Самая длинная серия',
      'История изменений целей недоступна',
    ),
    'th': (
      'สรุปช่วงเวลา',
      'รายไตรมาส',
      'ช่วงบันทึกต่อเนื่องยาวนานที่สุด',
      'ไม่มีประวัติการเปลี่ยนเป้าหมาย',
    ),
    'tr': (
      'Dönem özeti',
      'Üç aylık',
      'En uzun seri',
      'Hedef değişikliği geçmişi mevcut değil',
    ),
    'uk': (
      'Підсумок за період',
      'За квартал',
      'Найдовша серія',
      'Історія змін цілей недоступна',
    ),
    'ur': (
      'مدت کا خلاصہ',
      'سہ ماہی',
      'طویل ترین تسلسل',
      'اہداف میں تبدیلی کی تاریخ دستیاب نہیں',
    ),
    'vi': (
      'Tóm tắt giai đoạn',
      'Hàng quý',
      'Chuỗi dài nhất',
      'Không có lịch sử thay đổi mục tiêu',
    ),
    'zh-Hans': ('期间摘要', '季度', '最长连续记录', '无目标变更记录'),
    'zh-Hant': ('期間摘要', '季度', '最長連續記錄', '無目標變更記錄'),
  };
  final locale = BilLocalePolicy.canonicalTag(Localizations.localeOf(context));
  final (title, quarter, streak, goals) =
      translated[locale] ?? translated['en']!;
  return (title: title, quarter: quarter, streak: streak, goals: goals);
}

typedef _CalendarMetric = ({String key, String label, String value});

List<_CalendarMetric> _calendarReportMetrics(
  BuildContext context,
  WeeklyReportSnapshot report,
  MeasurementSystem units,
) {
  final strings = context.strings;
  final locale = Localizations.localeOf(context).toString();
  final integer = NumberFormat.decimalPattern(locale);
  final decimal = NumberFormat('0.#', locale);
  String count(int number) => integer.format(number);
  final weightUnit = UnitConverter.weightUnit(units);
  String weightValue(double kilograms) {
    final weight = UnitConverter.weightFromKg(kilograms, units);
    return '${decimal.format(weight)} $weightUnit';
  }

  final waterDays = report.days.where((day) => day.hasWater).length;
  final stepDays = report.days.where((day) => day.steps != null).length;
  final calories = report.averageRecordedCalories;
  final sleep = report.averageSleepHours;
  final weight = report.latestWeightKg;
  final weightChange = report.weightDirectionKg;
  return [
    (
      key: 'days',
      label: FeatureStrings.of(context).get('logged_days'),
      value: '${count(report.trackedDays)} / ${count(report.days.length)}',
    ),
    (
      key: 'streak',
      label: _calendarCopy(context).streak,
      value: count(report.longestLoggingStreak),
    ),
    if (calories != null)
      (
        key: 'calories',
        label: '${strings.text('Calories')} · ${strings.text('Average')}',
        value:
            '${decimal.format(calories)} kcal · '
            '${count(report.completeCalorieDays)} / ${count(report.foodDays)} '
            '${_t(context, 'days')}',
      ),
    if (waterDays > 0)
      (
        key: 'water',
        label: strings.text('Water'),
        value:
            '${count(report.totalWaterMl)} mL · '
            '${count(waterDays)} ${_t(context, 'days')}',
      ),
    if (report.totalSteps case final steps?)
      (
        key: 'steps',
        label: strings.text('Steps'),
        value: '${count(steps)} · ${count(stepDays)} ${_t(context, 'days')}',
      ),
    if (report.exerciseDays > 0)
      (
        key: 'activity',
        label: strings.text('Activity'),
        value: '${count(report.exerciseDays)} ${_t(context, 'days')}',
      ),
    if (sleep != null)
      (
        key: 'sleep',
        label: '${strings.text('Sleep')} · ${strings.text('Average')}',
        value:
            '${decimal.format(sleep)} h · '
            '${count(report.sleepDays)} ${_t(context, 'days')}',
      ),
    if (weight != null)
      (
        key: 'weight',
        label: strings.text('Weight'),
        value: weightValue(weight),
      ),
    if (weightChange != null)
      (
        key: 'weight-change',
        label: strings.text('Weight change'),
        value: weightValue(weightChange),
      ),
  ];
}

class _CalendarReportSummary extends ConsumerStatefulWidget {
  const _CalendarReportSummary({required this.initialDate});

  final DateTime initialDate;

  @override
  ConsumerState<_CalendarReportSummary> createState() =>
      _CalendarReportSummaryState();
}

class _CalendarReportSummaryState
    extends ConsumerState<_CalendarReportSummary> {
  late var _selected = widget.initialDate;
  var _period = CalendarReportPeriod.month;

  @override
  Widget build(BuildContext context) {
    final current = DateUtils.dateOnly(ref.watch(weeklyReportClockProvider)());
    final state = ref.watch(
      calendarReportProvider((
        period: _period,
        selected: _selected,
        current: current,
      )),
    );
    final window = ReportDateWindow.calendar(
      _period,
      selected: _selected,
      current: current,
    );
    final visibleRange = _humanWeekRange(context, window.first, window.last);
    final report = state.asData?.value;
    final databaseIdentity = ref.watch(databaseProvider);
    final units =
        ref.watch(measurementSystemProvider).asData?.value ??
        MeasurementSystem.metric;
    final copy = _calendarCopy(context);
    return Scaffold(
      appBar: AppBar(
        leading: bilBackButton(
          context,
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(copy.title),
        actions: [
          if (report != null && !report.isEmpty)
            IconButton(
              key: const Key('calendar-report-share-preview'),
              onPressed: () => _showSharePreview(
                context,
                report,
                visibleRange,
                databaseIdentity,
              ),
              icon: const Icon(Icons.ios_share_outlined),
              tooltip: MaterialLocalizations.of(context).shareButtonLabel,
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(12),
              child: SegmentedButton<CalendarReportPeriod>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: CalendarReportPeriod.month,
                    label: Text(_weeklySurfaceText(context, 'Monthly')),
                  ),
                  ButtonSegment(
                    value: CalendarReportPeriod.quarter,
                    label: Text(copy.quarter),
                  ),
                  ButtonSegment(
                    value: CalendarReportPeriod.year,
                    label: Text(_weeklySurfaceText(context, 'Annual')),
                  ),
                ],
                selected: {_period},
                onSelectionChanged: (selection) =>
                    setState(() => _period = selection.single),
              ),
            ),
            TextButton.icon(
              key: const Key('calendar-report-anchor'),
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(visibleRange),
              onPressed: () async {
                final picked = await showBilCrystalDatePicker(
                  context: context,
                  initialDate: _selected.isAfter(current) ? current : _selected,
                  firstDate: DateTime(2010),
                  lastDate: current,
                );
                if (mounted && picked != null) {
                  setState(() => _selected = picked);
                }
              },
            ),
            Expanded(
              child: state.when(
                skipLoadingOnReload: false,
                skipLoadingOnRefresh: false,
                loading: () => const Center(child: BilFeatureWelcomeStatus()),
                error: (_, _) => _Message(
                  _t(context, 'read_error'),
                  onRetry: () => ref.invalidate(
                    calendarReportProvider((
                      period: _period,
                      selected: _selected,
                      current: current,
                    )),
                  ),
                ),
                data: (report) {
                  final metrics = _calendarReportMetrics(
                    context,
                    report,
                    units,
                  );
                  final recordedDays = report.days.reversed
                      .where((day) => day.hasAnyRecord)
                      .toList();
                  return CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final metric in metrics)
                                _Value(
                                  metric.label,
                                  metric.value,
                                  key: ValueKey(
                                    'calendar-metric-${metric.key}',
                                  ),
                                ),
                              const SizedBox(height: 8),
                              _CalendarGoalHistory(
                                window: window,
                                emptyLabel: copy.goals,
                              ),
                            ],
                          ),
                        ),
                      ),
                      SliverList.builder(
                        itemCount: recordedDays.length,
                        itemBuilder: (context, index) {
                          final day = recordedDays[index];
                          final date = DateTime.parse(day.dayKey);
                          return ListTile(
                            key: ValueKey('calendar-day-${day.dayKey}'),
                            title: Text(
                              MaterialLocalizations.of(
                                context,
                              ).formatFullDate(date),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => context.push(
                              '/history?view=overview&date=${day.dayKey}',
                            ),
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showSharePreview(
    BuildContext context,
    WeeklyReportSnapshot report,
    String range,
    Object databaseIdentity,
  ) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _CalendarReportSharePreview(
        report: report,
        range: range,
        databaseIdentity: databaseIdentity,
      ),
    );
  }
}

class _CalendarReportSharePreview extends ConsumerStatefulWidget {
  const _CalendarReportSharePreview({
    required this.report,
    required this.range,
    required this.databaseIdentity,
  });

  final WeeklyReportSnapshot report;
  final String range;
  final Object databaseIdentity;

  @override
  ConsumerState<_CalendarReportSharePreview> createState() =>
      _CalendarReportSharePreviewState();
}

class _CalendarReportSharePreviewState
    extends ConsumerState<_CalendarReportSharePreview> {
  final _boundaryKey = GlobalKey();
  final _shareKey = GlobalKey();
  final _included = <String>{'days'};
  bool _sharing = false;

  Future<void> _share() async {
    if (_sharing ||
        _included.isEmpty ||
        !identical(widget.databaseIdentity, ref.read(databaseProvider))) {
      return;
    }
    final render = _boundaryKey.currentContext?.findRenderObject();
    final button = _shareKey.currentContext?.findRenderObject();
    if (render is! RenderRepaintBoundary || button is! RenderBox) return;
    final origin = button.localToGlobal(Offset.zero) & button.size;
    setState(() => _sharing = true);
    ui.Image? image;
    try {
      image = await ref.read(shareStudioImageCaptureProvider)(render);
      if (!mounted ||
          !identical(widget.databaseIdentity, ref.read(databaseProvider))) {
        return;
      }
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (!mounted ||
          !identical(widget.databaseIdentity, ref.read(databaseProvider))) {
        return;
      }
      if (data == null) throw StateError('Calendar report image unavailable');
      await ref
          .read(shareStudioShareClientProvider)
          .share(
            ShareParams(
              files: [
                XFile.fromData(
                  data.buffer.asUint8List(),
                  mimeType: 'image/png',
                ),
              ],
              fileNameOverrides: const ['bil-period-summary.png'],
              sharePositionOrigin: origin,
            ),
          );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.strings.text(
                'Could not prepare sharing data. Try again.',
              ),
            ),
          ),
        );
      }
    } finally {
      image?.dispose();
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!identical(widget.databaseIdentity, ref.watch(databaseProvider))) {
      return const SizedBox.shrink();
    }
    final units =
        ref.watch(measurementSystemProvider).asData?.value ??
        MeasurementSystem.metric;
    final metrics = _calendarReportMetrics(context, widget.report, units);
    final theme = Theme.of(context);
    final title = _calendarCopy(context).title;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            RepaintBoundary(
              key: _boundaryKey,
              child: ColoredBox(
                color: theme.colorScheme.surface,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleLarge),
                      Text(widget.range),
                      for (final metric in metrics)
                        if (_included.contains(metric.key))
                          _Value(
                            metric.label,
                            metric.value,
                            key: ValueKey('calendar-share-value-${metric.key}'),
                          ),
                    ],
                  ),
                ),
              ),
            ),
            for (final metric in metrics)
              CheckboxListTile(
                key: ValueKey('calendar-share-option-${metric.key}'),
                title: Text(metric.label),
                value: _included.contains(metric.key),
                onChanged: _sharing
                    ? null
                    : (include) {
                        setState(() {
                          if (include == true) {
                            _included.add(metric.key);
                          } else {
                            _included.remove(metric.key);
                          }
                        });
                      },
              ),
            FilledButton(
              key: _shareKey,
              onPressed: _sharing || _included.isEmpty ? null : _share,
              child: Text(MaterialLocalizations.of(context).shareButtonLabel),
            ),
          ],
        ),
      ),
    );
  }
}
