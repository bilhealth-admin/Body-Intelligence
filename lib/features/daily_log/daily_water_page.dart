import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/localization/app_localizations.dart';
import '../../data/repositories/daily_log_repository.dart';
import '../../data/repositories/water_repository.dart';
import '../nutrition/presentation/nutrition_entry_fields.dart';
import 'presentation/daily_log_input_sections.dart';
import 'presentation/daily_log_secondary_arrow.dart';
import 'presentation/diary_calendar_navigation.dart';
import 'providers/daily_log_provider.dart';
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
      router?.go(widget.returnPath ?? '/daily-log');
    }
  }

  void message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.strings.text(value))));
  }

  bool _visitIsCurrent(DateTime day, WaterRepository repository) =>
      mounted &&
      ref.read(selectedLogDateProvider) == day &&
      identical(ref.read(waterRepositoryProvider), repository);

  Future<bool> ensureDiaryOpen(DateTime day, WaterRepository repository) async {
    if (DateUtils.dateOnly(day).isAfter(DateUtils.dateOnly(DateTime.now()))) {
      final arabic = Localizations.localeOf(context).languageCode == 'ar';
      message(
        arabic
            ? 'اختر اليوم أو تاريخًا سابقًا لتسجيل الماء.'
            : 'Choose today or an earlier date to log water.',
      );
      return false;
    }
    final ledger = await ref.read(dailyLogRepositoryProvider).readLedger(day);
    if (!_visitIsCurrent(day, repository)) return false;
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
    final now = DateTime.now();
    final outcome = await mutations.add(
      repository: repository,
      occurredAt: DateTime(
        date.year,
        date.month,
        date.day,
        now.hour,
        now.minute,
      ),
      amountMl: amount,
      canWrite: () => ensureDiaryOpen(date, repository),
    );
    if (!_visitIsCurrent(date, repository)) return;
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
    final outcome = await mutations.delete(
      repository: repository,
      id: id,
      canWrite: () => ensureDiaryOpen(date, repository),
    );
    if (!_visitIsCurrent(date, repository)) return;
    if (outcome == WaterMutationOutcome.success) {
      _emptyEntryVisit = null;
      ref.invalidate(dailyWaterProvider);
      ref.invalidate(selectedDailyLedgerProvider);
    } else if (outcome == WaterMutationOutcome.failure) {
      message('Water entry could not be removed. Try again.');
    }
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
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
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
                    onDelete: deleteWater,
                    onRetry: () => ref.invalidate(dailyWaterProvider),
                  ),
                ],
              ),
      ),
    );
  }
}
