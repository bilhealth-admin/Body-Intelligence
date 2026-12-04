import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/localization/app_localizations.dart';
import '../../data/database/app_database.dart' show WaterEntry;
import '../../data/repositories/daily_log_repository.dart';
import '../../data/repositories/water_repository.dart';
import '../../shared/widgets/bil_pearl_material.dart';
import '../nutrition/presentation/nutrition_entry_fields.dart';
import 'presentation/daily_log_input_sections.dart';
import 'presentation/daily_log_secondary_arrow.dart';
import 'presentation/diary_calendar_navigation.dart';
import 'presentation/diary_route_day_scope.dart';
import 'providers/daily_log_provider.dart';
import 'providers/diary_capture_day.dart';
import 'providers/diary_day_policy_provider.dart';
import 'water_mutation_coordinator.dart';
import 'water_volume_unit.dart';

class DailyWaterPage extends ConsumerStatefulWidget {
  const DailyWaterPage({super.key, this.returnPath});

  final String? returnPath;

  @override
  ConsumerState<DailyWaterPage> createState() => _DailyWaterPageState();
}

class _DailyWaterPageState extends ConsumerState<DailyWaterPage> {
  final amountController = TextEditingController(text: '250');
  late final WaterMutationCoordinator mutations;
  WaterVolumeUnit _unit = WaterVolumeUnit.milliliters;
  Object? _emptyEntryVisit;

  bool get saving => mutations.busy;

  @override
  void initState() {
    super.initState();
    mutations = WaterMutationCoordinator(
      onBusyChanged: (_) {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    amountController.dispose();
    super.dispose();
  }

  void leave() {
    final router = GoRouter.maybeOf(context);
    final navigator = Navigator.maybeOf(context);
    if (router?.canPop() ?? navigator?.canPop() ?? false) {
      if (router != null) {
        router.pop();
      } else {
        navigator!.pop();
      }
    } else {
      final target = widget.returnPath ?? '/daily-log';
      router?.go(
        target,
        extra: target == '/daily-log'
            ? DiaryRouteDay.fromSelection(context, ref)
            : null,
      );
    }
  }

  void message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.strings.text(value))));
  }

  bool _visitIsCurrent(
    DateTime day,
    WaterRepository repository,
    Object diaryVisit,
  ) =>
      mounted &&
      ref.read(selectedLogDateProvider) == day &&
      identical(ref.read(waterRepositoryProvider), repository) &&
      identical(ref.read(diaryDateVisitProvider), diaryVisit);

  Future<bool> ensureDiaryOpen(
    DateTime day,
    WaterRepository repository,
    Object diaryVisit,
  ) async {
    final now = ref.read(dailyLogCalendarClockProvider)();
    final policy = ref.read(diaryDayPolicyProvider).asData?.value;
    if (policy == null) {
      message(
        Localizations.localeOf(context).languageCode == 'ar'
            ? 'يوم اليومية غير متاح الآن. حاول مجددًا.'
            : 'The diary day is unavailable. Try again.',
      );
      return false;
    }
    final today = DateUtils.dateOnly(
      policy.resolve(occurredAt: now).localDisplayDate,
    );
    if (DateUtils.dateOnly(day).isAfter(today)) {
      final arabic = Localizations.localeOf(context).languageCode == 'ar';
      message(
        arabic
            ? 'اختر اليوم أو تاريخًا سابقًا لتسجيل الماء.'
            : 'Choose today or an earlier date to log water.',
      );
      return false;
    }
    final ledger = await ref.read(dailyLogRepositoryProvider).readLedger(day);
    if (!_visitIsCurrent(day, repository, diaryVisit)) return false;
    if (ledger.state != DayLifecycleState.closed) return true;
    message('Reopen the completed diary before making changes.');
    return false;
  }

  void changeUnit(WaterVolumeUnit next) {
    if (next == _unit || saving) return;
    final amount = _unit.toMilliliters(
      parseNutritionNumber(amountController.text),
    );
    setState(() {
      _unit = next;
      amountController.text = amount == null
          ? ''
          : next.formatMilliliters(amount, 'en');
    });
  }

  Future<void> addWater([int? quickAmount]) async {
    if (saving) return;
    final amount =
        quickAmount ??
        _unit.toMilliliters(parseNutritionNumber(amountController.text));
    if (amount == null) {
      message('Enter a water amount from 1 to 5000 ml.');
      return;
    }
    final date = ref.read(selectedLogDateProvider);
    final repository = ref.read(waterRepositoryProvider);
    final diaryVisit = ref.read(diaryDateVisitProvider);
    final now = ref.read(dailyLogCalendarClockProvider)();
    final liveDay = ref
        .read(diaryDayPolicyProvider)
        .asData
        ?.value
        .resolve(occurredAt: now)
        .localDisplayDate;
    final outcome = await mutations.add(
      repository: repository,
      occurredAt: now,
      diaryDate: date,
      amountMl: amount,
      exportCurrentEvent: liveDay != null && DateUtils.isSameDay(liveDay, date),
      canWrite: () => ensureDiaryOpen(date, repository, diaryVisit),
      captureEvidence: () => captureSelectedDiaryDayEvidence(
        ref,
        diaryDate: date,
        occurredAt: now,
      ),
      isCurrent: () => _visitIsCurrent(date, repository, diaryVisit),
    );
    if (!_visitIsCurrent(date, repository, diaryVisit)) return;
    if (outcome == WaterMutationOutcome.success) {
      amountController.clear();
      _emptyEntryVisit = null;
      ref.invalidate(dailyWaterProvider);
      ref.invalidate(selectedDailyLedgerProvider);
    } else if (outcome == WaterMutationOutcome.failure) {
      message('Water could not be saved. Try again.');
    }
  }

  Future<void> deleteWater(int id) async {
    final date = ref.read(selectedLogDateProvider);
    final repository = ref.read(waterRepositoryProvider);
    final diaryVisit = ref.read(diaryDateVisitProvider);
    final outcome = await mutations.delete(
      repository: repository,
      id: id,
      canWrite: () => ensureDiaryOpen(date, repository, diaryVisit),
    );
    if (!_visitIsCurrent(date, repository, diaryVisit)) return;
    if (outcome == WaterMutationOutcome.success) {
      _emptyEntryVisit = null;
      ref.invalidate(dailyWaterProvider);
      ref.invalidate(selectedDailyLedgerProvider);
    } else if (outcome == WaterMutationOutcome.failure) {
      message('Water entry could not be removed. Try again.');
    }
  }

  Future<void> editWater(WaterEntry entry) async {
    if (saving) return;
    final date = ref.read(selectedLogDateProvider);
    final repository = ref.read(waterRepositoryProvider);
    final visit = ref.read(diaryDateVisitProvider);
    bool current() => _visitIsCurrent(date, repository, visit);

    final unit = _unit;
    final form = GlobalKey<FormState>();
    var input = unit.formatMilliliters(entry.amountMl, 'en');
    var submitting = false;
    var failed = false;
    await showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final copy = dialogContext.strings;
          final label = switch (unit) {
            WaterVolumeUnit.milliliters => 'Water amount (ml)',
            WaterVolumeUnit.liters => 'Water amount (L)',
            WaterVolumeUnit.usFluidOunces => 'Water amount (US fl oz)',
          };
          final failureCopy = Localizations.localeOf(dialogContext).languageCode ==
                  'ar'
              ? 'تعذّر حفظ كمية الماء. حاول مجددًا.'
              : copy.text('Water could not be saved. Try again.');

          int? readAmount() => unit.toMilliliters(parseNutritionNumber(input));

          Future<void> save() async {
            if (submitting || form.currentState?.validate() != true) return;
            if (!current()) {
              Navigator.of(dialogContext).pop();
              return;
            }
            final amount = readAmount();
            if (amount == null) return;
            setDialogState(() {
              submitting = true;
              failed = false;
            });

            final outcome = await mutations.edit(
              repository: repository,
              entry: entry,
              amountMl: amount,
              canWrite: () => ensureDiaryOpen(date, repository, visit),
              isCurrent: current,
            );
            final stillCurrent = current();
            final saved = outcome == WaterMutationOutcome.success;
            if (saved && stillCurrent) {
              ref.invalidate(dailyWaterProvider);
              ref.invalidate(selectedDailyLedgerProvider);
            }
            if (!dialogContext.mounted) return;
            if (saved || !stillCurrent) {
              final dialog = ModalRoute.of(dialogContext);
              if (dialog?.isCurrent == true) {
                Navigator.of(dialogContext).pop();
              }
              return;
            }
            setDialogState(() {
              submitting = false;
              failed = outcome == WaterMutationOutcome.failure;
            });
          }

          return PopScope(
            canPop: !submitting,
            child: BilPearlMaterialAlertDialog(
              title: Text(copy.text('Edit')),
              content: Form(
                key: form,
                child: TextFormField(
                  key: const Key('daily-water-edit-amount'),
                  initialValue: input,
                  autofocus: true,
                  readOnly: submitting,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: copy.text(label),
                    errorText: failed ? failureCopy : null,
                  ),
                  onChanged: (value) {
                    input = value;
                    if (failed) setDialogState(() => failed = false);
                  },
                  onFieldSubmitted: (_) => save(),
                  validator: (_) => readAmount() == null
                      ? copy.text('Enter a water amount from 1 to 5000 ml.')
                      : null,
                ),
              ),
              actions: [
                TextButton(
                  onPressed: submitting
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: Text(copy.text('Cancel')),
                ),
                FilledButton(
                  onPressed: submitting ? null : save,
                  child: Text(copy.text('Save')),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canvas = theme.brightness == Brightness.dark
        ? theme.colorScheme.surfaceContainerLowest
        : const Color(0xFFF5F5F8);
    final date = ref.watch(selectedLogDateProvider);
    final entries = ref.watch(dailyWaterProvider);
    final visit = ref.watch(diaryDateVisitProvider);
    final showEmptyState =
        !identical(_emptyEntryVisit, visit) &&
        !entries.isLoading &&
        entries.asData?.value.isEmpty == true;
    final today = DateUtils.dateOnly(
      ref.watch(currentDiaryDayResolverProvider)().localDisplayDate,
    );
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final routerCanPop = GoRouter.maybeOf(context)?.canPop() ?? false;
    final navigatorCanPop = Navigator.maybeOf(context)?.canPop() ?? false;
    final calendar = DiaryCalendarNavigation(
      date: date,
      lastDate: today,
      arabic: arabic,
      busy: saving,
    );
    return PopScope(
      canPop: !saving && (routerCanPop || navigatorCanPop),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !saving) leave();
      },
      child: Scaffold(
        key: const Key('daily-water-page'),
        backgroundColor: canvas,
        appBar: AppBar(
          backgroundColor: canvas,
          surfaceTintColor: Colors.transparent,
          leading: dailyLogSecondaryBackButton(
            onPressed: saving ? null : leave,
          ),
          title: Text(
            context.strings.text('Water'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        body: showEmptyState
            ? CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    sliver: SliverToBoxAdapter(child: calendar),
                  ),
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: SafeArea(
                      top: false,
                      child: DailyWaterEmptyState(
                        onAdd: saving
                            ? null
                            : () => setState(() {
                                _emptyEntryVisit = visit;
                              }),
                      ),
                    ),
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 148),
                children: [
                  calendar,
                  const SizedBox(height: 8),
                  DailyWaterSection(
                    arabic: arabic,
                    controller: amountController,
                    entries: entries,
                    saving: saving,
                    unit: _unit,
                    onUnitChanged: changeUnit,
                    onAdd: addWater,
                    onEdit: editWater,
                    onDelete: deleteWater,
                    onRetry: () => ref.invalidate(dailyWaterProvider),
                  ),
                ],
              ),
      ),
    );
  }
}
