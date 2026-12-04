part of 'meal_planner_page.dart';

extension _MealPlannerSchedule on _MealPlannerPageState {
  String _planScheduleLabel(BuildContext context) {
    final l10n = MaterialLocalizations.of(context);
    final schedule = _draftSchedule;
    if (schedule == null) return l10n.dateRangePickerHelpText;
    return '${l10n.formatShortDate(schedule.start)} – '
        '${l10n.formatShortDate(schedule.end)}';
  }

  Future<void> _selectPlanSchedule() async {
    final repository = _boundRepository;
    if (repository == null ||
        !_canEditPlan ||
        !_isActiveRepository(repository)) {
      return;
    }
    final epoch = _loadEpoch;
    final initial = _draftSchedule;
    final schedule = await showDialog<MealPlanSchedule>(
      context: context,
      builder: (_) => _MealPlanScheduleDialog(initial: initial),
    );
    if (schedule == null || !_isCurrent(epoch, repository) || !_canEditPlan) {
      return;
    }
    _updateMealPlannerState(() => _draftSchedule = schedule);
  }
}

class _MealPlanScheduleDialog extends StatefulWidget {
  const _MealPlanScheduleDialog({this.initial});

  final MealPlanSchedule? initial;

  @override
  State<_MealPlanScheduleDialog> createState() =>
      _MealPlanScheduleDialogState();
}

class _MealPlanScheduleDialogState extends State<_MealPlanScheduleDialog> {
  late DateTime _start =
      widget.initial?.start ?? DateUtils.dateOnly(DateTime.now());
  late DateTime _end =
      widget.initial?.end ?? DateUtils.addDaysToDate(_start, 6);
  late Set<int> _selected = widget.initial?.selectedDays.toSet() ?? _allDates();

  List<DateTime> get _dates => [
    for (
      var date = _start;
      !date.isAfter(_end);
      date = DateUtils.addDaysToDate(date, 1)
    )
      date,
  ];

  Set<int> _allDates() => {for (final (index, _) in _dates.indexed) index};

  Future<void> _pickDate({required bool start}) async {
    final l10n = MaterialLocalizations.of(context);
    final currentYear = DateTime.now().year;
    final earliestStart = DateTime(min(currentYear - 1, _start.year));
    final latestStart = DateTime(max(currentYear + 2, _start.year), 12, 31);
    final chosen = await showBilCrystalDatePicker(
      context: context,
      initialDate: start ? _start : _end,
      firstDate: start ? earliestStart : _start,
      lastDate: start
          ? latestStart
          : DateUtils.addDaysToDate(_start, MealPlanSchedule.maxDays - 1),
      helpText: start ? l10n.dateRangeStartLabel : l10n.dateRangeEndLabel,
    );
    if (chosen == null || !mounted) return;
    setState(() {
      if (start) {
        final duration = _dates.length;
        _start = chosen;
        _end = DateUtils.addDaysToDate(chosen, duration - 1);
      } else {
        _end = chosen;
      }
      _selected = _allDates();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = MaterialLocalizations.of(context);
    return BilPearlMaterialAlertDialog(
      scrollable: true,
      title: Text(l10n.dateRangePickerHelpText),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton(
            onPressed: () => _pickDate(start: true),
            child: Text(
              '${l10n.dateRangeStartLabel} · ${l10n.formatShortDate(_start)}',
            ),
          ),
          OutlinedButton(
            onPressed: () => _pickDate(start: false),
            child: Text(
              '${l10n.dateRangeEndLabel} · ${l10n.formatShortDate(_end)}',
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (index, date) in _dates.indexed)
                FilterChip(
                  key: ValueKey('meal-planner-date-$index'),
                  label: Text(l10n.formatMediumDate(date)),
                  selected: _selected.contains(index),
                  onSelected: (selected) => setState(() {
                    if (selected) {
                      _selected.add(index);
                    } else {
                      _selected.remove(index);
                    }
                  }),
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancelButtonLabel),
        ),
        FilledButton(
          key: const Key('confirm-meal-plan-dates'),
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.pop(
                  context,
                  MealPlanSchedule(
                    start: _start,
                    end: _end,
                    selectedDays: _selected,
                  ),
                ),
          child: Text(l10n.okButtonLabel),
        ),
      ],
    );
  }
}
