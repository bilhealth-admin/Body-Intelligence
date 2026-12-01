import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/widgets/calendar/bil_crystal_date_picker.dart';
import '../providers/daily_log_provider.dart';
import 'daily_log_summary_widgets.dart';

DateTime diaryCalendarClamp(DateTime value, DateTime lastDate) {
  final first = DateTime(2000);
  final last = DateUtils.dateOnly(lastDate);
  final day = DateUtils.dateOnly(value);
  if (day.isBefore(first)) return first;
  if (day.isAfter(last)) return last;
  return day;
}

DateTime diaryCalendarStep(DateTime day, int delta, DateTime lastDate) =>
    diaryCalendarClamp(DateUtils.addDaysToDate(day, delta), lastDate);

class DiaryCalendarNavigation extends ConsumerWidget {
  const DiaryCalendarNavigation({
    super.key,
    required this.date,
    required this.lastDate,
    required this.arabic,
    this.today,
    this.busy = false,
    this.todayHeader = false,
    this.onBack,
    this.onProfile,
  });

  final DateTime date, lastDate;
  final DateTime? today;
  final bool arabic, busy, todayHeader;
  final VoidCallback? onBack, onProfile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentVisit = ref.watch(diaryDateVisitProvider);
    final first = DateTime(2000);
    final last = DateUtils.dateOnly(lastDate);
    final day = DateUtils.dateOnly(date);
    void step(int days) {
      // Two button activations may arrive before the next frame.
      final current = DateUtils.dateOnly(ref.read(selectedLogDateProvider));
      if (days < 0 && !current.isAfter(first) ||
          days > 0 && !current.isBefore(last)) {
        return;
      }
      ref.read(selectedLogDateProvider.notifier).state = diaryCalendarStep(
        current,
        days,
        last,
      );
    }

    Future<void> pick() async {
      final visit = currentVisit;
      final picked = await showBilCrystalDatePicker(
        context: context,
        initialDate: diaryCalendarClamp(
          ref.read(selectedLogDateProvider),
          last,
        ),
        firstDate: first,
        lastDate: last,
      );
      if (!context.mounted ||
          picked == null ||
          ModalRoute.isCurrentOf(context) == false ||
          !identical(visit, ref.read(diaryDateVisitProvider))) {
        return;
      }
      ref.read(selectedLogDateProvider.notifier).state = DateUtils.dateOnly(
        picked,
      );
    }

    return DiaryDateNavigator(
      date: date,
      today: today,
      arabic: arabic,
      todayHeader: todayHeader,
      onBack: onBack,
      onProfile: onProfile,
      onPrevious: !busy && day.isAfter(first) ? () => step(-1) : null,
      onNext: !busy && day.isBefore(last) ? () => step(1) : null,
      onPick: busy ? null : pick,
    );
  }
}
