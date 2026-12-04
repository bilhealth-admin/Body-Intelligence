part of 'wellness_tools_pages.dart';

extension _CompletedFastingHistory on _FastingTimerPageState {
  String _historyText(String key) =>
      FastingHistoryRuntimeCopy.text(key, Localizations.localeOf(context));

  List<Widget> _completedHistory(AsyncValue<FastingHistorySnapshot> value) {
    if (value.hasError || value.asData?.value.readable == false) {
      return [
        TextButton.icon(
          key: const Key('fasting-history-retry'),
          onPressed: busy
              ? null
              : () => ref.invalidate(fastingHistorySnapshotProvider),
          icon: const Icon(Icons.refresh_rounded),
          label: Text(_historyText(FastingHistoryRuntimeCopy.unavailable)),
        ),
      ];
    }
    final records =
        value.asData?.value.records ?? const <FastingHistoryRecord>[];
    if (records.isEmpty) return const [];
    return [
      const SizedBox(height: 12),
      Text(
        tr('Intermittent fasting history', 'سجل الصيام المتقطع'),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      for (final record in records)
        ListTile(
          key: ValueKey('fasting-history-row-${record.occurrence}'),
          leading: Icon(
            record.entry.reachedTarget
                ? Icons.check_circle_outline_rounded
                : Icons.history_rounded,
          ),
          title: Directionality(
            textDirection: TextDirection.ltr,
            child: Text(clock(record.entry.duration)),
          ),
          subtitle: Text(
            '${MaterialLocalizations.of(context).formatMediumDate(record.entry.startedAt.toLocal())} · '
            '${tr('Target', 'الهدف')} ${record.entry.targetHours}h · '
            '${record.entry.reachedTarget ? tr('Reached', 'تم بلوغه') : tr('Ended early', 'انتهى مبكرًا')}',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: ValueKey('fasting-history-edit-${record.occurrence}'),
                tooltip: _historyText(FastingHistoryRuntimeCopy.editRecord),
                onPressed: busy
                    ? null
                    : () => _changeCompletedFast(record, edit: true),
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                key: ValueKey('fasting-history-delete-${record.occurrence}'),
                tooltip: _historyText(FastingHistoryRuntimeCopy.deleteRecord),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                onPressed: busy
                    ? null
                    : () => _changeCompletedFast(record, edit: false),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          ),
        ),
    ];
  }

  Future<void> _changeCompletedFast(
    FastingHistoryRecord record, {
    required bool edit,
  }) async {
    if (busy) return;
    final repository = ref.read(fastingHistoryRepositoryProvider);
    final visit = ref.read(fastingHistoryOwnerVisitProvider);
    bool current() =>
        mounted &&
        identical(visit, ref.read(fastingHistoryOwnerVisitProvider)) &&
        identical(repository, ref.read(fastingHistoryRepositoryProvider));
    if (!repository.owns(record)) return;
    // A dialog can outlive its original account visit.
    final FastingHistoryEntry? replacement;
    if (edit) {
      replacement = await showDialog<FastingHistoryEntry>(
        context: context,
        builder: (_) => _CompletedFastEditor(entry: record.entry),
      );
      if (replacement == null) return;
    } else {
      replacement = null;
      if (await _confirmCompletedFastDelete() != true) return;
    }

    if (!current() || busy) return;
    _updateState(() => busy = true);
    try {
      final next = replacement == null
          ? await repository.delete(record, isCurrent: current)
          : await repository.correct(record, replacement, isCurrent: current);
      if (!mounted || !current()) return;
      if (next == null) {
        _message(_historyText(FastingHistoryRuntimeCopy.changed));
        return;
      }
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ref.invalidate(weeklyReportProvider);
    } on Object {
      if (current()) {
        _message(
          _historyText(
            edit
                ? FastingHistoryRuntimeCopy.editFailed
                : FastingHistoryRuntimeCopy.failed,
          ),
        );
      }
    } finally {
      if (current()) _updateState(() => busy = false);
    }
  }

  Future<bool?> _confirmCompletedFastDelete() {
    final deleteTitle = _historyText(FastingHistoryRuntimeCopy.deleteRecord);
    final confirmation = _historyText(FastingHistoryRuntimeCopy.confirmation);
    final cancel = tr('Cancel', 'إلغاء');
    final delete = tr('Delete', 'حذف');
    return showDialog<bool>(
      context: context,
      builder: (dialog) => BilPearlMaterialAlertDialog(
        title: Text(deleteTitle),
        content: Text(confirmation),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(cancel),
          ),
          FilledButton(
            key: const Key('fasting-history-confirm-delete'),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(delete),
          ),
        ],
      ),
    );
  }
}

class _CompletedFastEditor extends StatefulWidget {
  const _CompletedFastEditor({required this.entry});

  final FastingHistoryEntry entry;

  @override
  State<_CompletedFastEditor> createState() => _CompletedFastEditorState();
}

class _CompletedFastEditorState extends State<_CompletedFastEditor> {
  late DateTime _start = widget.entry.startedAt.toLocal();
  late DateTime _end = widget.entry.endedAt.toLocal();
  late int _target = widget.entry.targetHours;
  bool _unavailableTime = false;

  Future<void> _pickInstant({required bool start}) async {
    final before = start ? _start : _end;
    final now = DateTime.now();
    final upper = before.isAfter(now) ? before : now;
    final minimum = DateTime(1900);
    final date = await showBilCrystalDatePicker(
      context: context,
      initialDate: before,
      firstDate: before.isBefore(minimum) ? before : minimum,
      lastDate: upper,
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(before),
    );
    if (!mounted || time == null) return;
    if (dayKeyFor(date) == dayKeyFor(before) &&
        time == TimeOfDay.fromDateTime(before)) {
      setState(() => _unavailableTime = false);
      return;
    }
    final selected = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    // The device may advance a nonexistent local time at a clock change.
    if (TimeOfDay.fromDateTime(selected) != time ||
        dayKeyFor(selected) != dayKeyFor(date)) {
      setState(() => _unavailableTime = true);
      return;
    }
    setState(() {
      _unavailableTime = false;
      if (start) {
        _start = selected;
      } else {
        _end = selected;
      }
    });
  }

  void _save() {
    final formerDay = dayKeyFor(widget.entry.endedAt.toLocal());
    final selectedDay = dayKeyFor(_end);
    Navigator.pop(
      context,
      FastingHistoryEntry(
        startedAt: _start,
        endedAt: _end,
        targetHours: _target,
        endedDayKey: selectedDay == formerDay
            ? widget.entry.endedDayKey
            : selectedDay,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final local = MaterialLocalizations.of(context);
    String copy(String key) => FastingHistoryRuntimeCopy.text(key, locale);
    String format(DateTime instant) =>
        '${local.formatMediumDate(instant)} · ${TimeOfDay.fromDateTime(instant).format(context)}';
    final invalid =
        _unavailableTime ||
        !_end.isAfter(_start) ||
        _end.isAfter(DateTime.now());
    final changed =
        !_start.isAtSameMomentAs(widget.entry.startedAt) ||
        !_end.isAtSameMomentAs(widget.entry.endedAt) ||
        _target != widget.entry.targetHours;

    return BilPearlMaterialAlertDialog(
      scrollable: true,
      title: Text(copy(FastingHistoryRuntimeCopy.editRecord)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            key: const Key('fasting-history-edit-start'),
            contentPadding: EdgeInsets.zero,
            title: Text(copy(FastingHistoryRuntimeCopy.editStart)),
            subtitle: Text(format(_start)),
            onTap: () => _pickInstant(start: true),
          ),
          ListTile(
            key: const Key('fasting-history-edit-end'),
            contentPadding: EdgeInsets.zero,
            title: Text(copy(FastingHistoryRuntimeCopy.editEnd)),
            subtitle: Text(format(_end)),
            onTap: () => _pickInstant(start: false),
          ),
          DropdownButtonFormField<int>(
            key: const Key('fasting-history-edit-target'),
            initialValue: _target,
            decoration: InputDecoration(
              labelText: copy(FastingHistoryRuntimeCopy.editTarget),
            ),
            isExpanded: true,
            items: [
              for (var hours = 1; hours <= 48; hours++)
                DropdownMenuItem(
                  value: hours,
                  child: Text(local.formatDecimal(hours)),
                ),
            ],
            onChanged: (hours) {
              if (hours != null) setState(() => _target = hours);
            },
          ),
          if (invalid)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                copy(FastingHistoryRuntimeCopy.invalidTimes),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(local.cancelButtonLabel),
        ),
        FilledButton(
          key: const Key('fasting-history-confirm-edit'),
          onPressed: !invalid && changed ? _save : null,
          child: Text(wellnessCopy(context, 'Save', 'حفظ')),
        ),
      ],
    );
  }
}
