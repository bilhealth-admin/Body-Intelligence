import '../../shared/widgets/bil_pearl_feature_welcome.dart';
import '../../shared/widgets/bil_pearl_material.dart';
import '../../shared/widgets/bil_navigation_feedback.dart';
import '../../shared/widgets/bil_controller_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/localization/app_localizations.dart';
import '../../app/localization/runtime_copy_nutrition_goal_schedule.dart';
import '../../data/database/date_keys.dart';
import '../../data/repositories/nutrition_goal_schedule_repository.dart';
import '../commerce/domain/commerce_entitlement.dart';
import '../commerce/domain/commerce_plan.dart';
import '../commerce/domain/subscription_state.dart';
import '../commerce/providers/commerce_providers.dart';
import '../daily_log/domain/diary_meal_slot.dart';
import '../daily_log/providers/diary_meal_slots_provider.dart';
import '../profile/providers/user_profile_provider.dart';
import '../daily_log/providers/daily_log_provider.dart';
import '../nutrition/providers/nutrition_goal_snapshot_provider.dart';
import '../nutrition/domain/nutrition_goal_snapshot.dart';

class NutritionGoalSchedulePage extends ConsumerStatefulWidget {
  const NutritionGoalSchedulePage({
    super.key,
    this.initialMeal,
    this.initialDate,
  });
  final String? initialMeal;
  final DateTime? initialDate;

  @override
  ConsumerState<NutritionGoalSchedulePage> createState() =>
      _NutritionGoalSchedulePageState();
}

class _NutritionGoalSchedulePageState
    extends ConsumerState<NutritionGoalSchedulePage> {
  String? _savingTarget;

  @override
  Widget build(BuildContext context) {
    final schedule = ref.watch(nutritionGoalScheduleProvider);
    final initialMeal = widget.initialMeal;
    final mealFocus = initialMeal != null && isDiaryMealSlotId(initialMeal);
    final date =
        widget.initialDate ?? ref.watch<DateTime>(selectedLogDateProvider);
    final slots = ref.watch(diaryMealSlotsProvider);
    final customSlots = slots.isLoading
        ? const <DiaryMealSlot>[]
        : slots.asData?.value
                  .where((slot) => !slot.isLegacy && !slot.archived)
                  .toList() ??
              const <DiaryMealSlot>[];
    final customGoalsUnlocked =
        customSlots.isNotEmpty &&
        _mayEditCustomGoals(
          ref.watch(verifiedSubscriptionAccessProvider).asData?.value,
        );
    final effectiveDay = DateFormat.yMMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(date);
    final defaultGoal = mealFocus
        ? null
        : ref.watch(defaultNutritionGoalTargetProvider);
    final defaultLoading =
        !mealFocus &&
        defaultGoal == null &&
        ref.watch(nutritionGoalSnapshotProvider).isLoading;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _text(
            context,
            mealFocus
                ? NutritionGoalScheduleRuntimeCopy.goalsByMeal
                : NutritionGoalScheduleRuntimeCopy.scheduledGoals,
          ),
        ),
      ),
      body: schedule.when(
        loading: () => const Center(child: BilFeatureWelcomeStatus()),
        error: (_, _) => Center(
          child: Text(
            _text(context, NutritionGoalScheduleRuntimeCopy.goalsUnavailable),
          ),
        ),
        data: (value) => ListView(
          children: [
            if (!mealFocus) ...[
              _section(
                context,
                NutritionGoalScheduleRuntimeCopy.differentGoalsByDay,
              ),
              for (var day = 1; day <= 7; day++)
                _targetTile(
                  context,
                  _weekday(context, day),
                  value.dayTargets[day],
                  _savingTarget == null &&
                          (value.dayTargets[day] != null || defaultGoal != null)
                      ? () => _editAndSave(
                          operationKey: 'day:$day',
                          initial: value.dayTargets[day] ?? defaultGoal!,
                          usesDefault: value.dayTargets[day] == null,
                          save: (repository, target, isCurrent) => repository
                              .saveDay(day, target, isCurrent: isCurrent),
                        )
                      : null,
                  isSaving: _savingTarget == 'day:$day',
                  isLoading: value.dayTargets[day] == null && defaultLoading,
                  unavailable:
                      value.dayTargets[day] == null &&
                      defaultGoal == null &&
                      !defaultLoading,
                ),
            ],
            _section(context, NutritionGoalScheduleRuntimeCopy.goalsByMeal),
            for (final meal in const <(String, String)>[
              ('breakfast', NutritionGoalScheduleRuntimeCopy.breakfast),
              ('lunch', NutritionGoalScheduleRuntimeCopy.lunch),
              ('dinner', NutritionGoalScheduleRuntimeCopy.dinner),
              ('snack', NutritionGoalScheduleRuntimeCopy.snack),
            ])
              _targetTile(
                context,
                _text(context, meal.$2),
                value.mealTargets[meal.$1],
                _savingTarget == null
                    ? () => _editAndSave(
                        operationKey: 'meal:${meal.$1}',
                        initial: value.mealTargets[meal.$1],
                        save: (repository, target, isCurrent) => repository
                            .saveMeal(meal.$1, target, isCurrent: isCurrent),
                      )
                    : null,
                isSaving: _savingTarget == 'meal:${meal.$1}',
                key: Key('nutrition-meal-goal-${meal.$1}'),
                selected: mealFocus && widget.initialMeal == meal.$1,
              ),
            for (final slot in customSlots)
              _targetTile(
                context,
                slot.displayName ?? context.strings.text('Meal'),
                customGoalsUnlocked ? value.mealTargetFor(slot.id, date) : null,
                _savingTarget == null && customGoalsUnlocked
                    ? () => _editAndSave(
                        operationKey: 'meal:${slot.id}',
                        initial: value.mealTargetFor(slot.id, date),
                        customTarget: (slot: slot.id, day: date),
                        save: (repository, target, isCurrent) =>
                            repository.saveCustomMeal(
                              slot.id,
                              date,
                              target,
                              isCurrent: isCurrent,
                            ),
                      )
                    : null,
                key: Key('nutrition-meal-goal-${slot.id}'),
                isSaving: _savingTarget == 'meal:${slot.id}',
                selected: initialMeal == slot.id,
                locked: !customGoalsUnlocked,
                dateLabel: effectiveDay,
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _editAndSave({
    required String operationKey,
    required NutritionGoalTarget? initial,
    bool usesDefault = false,
    ({String slot, DateTime day})? customTarget,
    required Future<void> Function(
      NutritionGoalScheduleRepository repository,
      NutritionGoalTarget? target,
      bool Function() isCurrent,
    )
    save,
  }) async {
    final repository = ref.read(nutritionGoalScheduleRepositoryProvider);
    final preferences = ref.read(preferencesRepositoryProvider);
    final owner = preferences.localOwnerId;
    final visit = ref.read(nutritionGoalOwnerVisitProvider);
    final schedule = ref.read(nutritionGoalScheduleProvider).asData?.value;
    bool customIsCurrent() {
      if (customTarget == null) return true;
      final access = ref.read(verifiedSubscriptionAccessProvider).asData?.value;
      final slots = ref.read(diaryMealSlotsProvider);
      return _mayEditCustomGoals(access) &&
          dayKeyFor(widget.initialDate ?? ref.read(selectedLogDateProvider)) ==
              dayKeyFor(customTarget.day) &&
          !slots.isLoading &&
          (slots.asData?.value.any(
                (slot) => slot.id == customTarget.slot && !slot.archived,
              ) ??
              false);
    }

    bool isCurrent() =>
        mounted &&
        schedule != null &&
        identical(visit, ref.read(nutritionGoalOwnerVisitProvider)) &&
        identical(preferences, ref.read(preferencesRepositoryProvider)) &&
        owner == ref.read(preferencesRepositoryProvider).localOwnerId &&
        identical(
          repository,
          ref.read(nutritionGoalScheduleRepositoryProvider),
        ) &&
        identical(
          schedule,
          ref.read(nutritionGoalScheduleProvider).asData?.value,
        ) &&
        customIsCurrent() &&
        (!usesDefault ||
            (initial != null &&
                _sameGoal(
                  initial,
                  ref.read(defaultNutritionGoalTargetProvider),
                )));
    if (!isCurrent()) return;
    final result = await _edit(
      context,
      initial,
      isCurrent,
      usesDefault,
      customTarget: customTarget != null,
    );
    if (!mounted || !result.$1 || !isCurrent()) return;

    setState(() => _savingTarget = operationKey);
    try {
      await save(repository, result.$2, isCurrent);
    } catch (_) {
      if (!mounted || !isCurrent()) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              _text(
                context,
                NutritionGoalScheduleRuntimeCopy.goalCouldNotBeSaved,
              ),
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _savingTarget = null);
    }
  }

  Widget _section(BuildContext context, String source) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
    child: Text(
      _text(context, source),
      style: Theme.of(context).textTheme.titleMedium,
    ),
  );

  Widget _targetTile(
    BuildContext context,
    String title,
    NutritionGoalTarget? target,
    VoidCallback? onTap, {
    bool isSaving = false,
    bool isLoading = false,
    bool unavailable = false,
    bool locked = false,
    String? dateLabel,
    Key? key,
    bool selected = false,
  }) => ListTile(
    key: key,
    selected: selected,
    title: Text(title),
    subtitle: Text(
      locked
          ? context.strings.text('Premium')
          : [
              ?dateLabel,
              target == null
                  ? _text(
                      context,
                      unavailable
                          ? NutritionGoalScheduleRuntimeCopy.goalsUnavailable
                          : NutritionGoalScheduleRuntimeCopy.useDefaultGoal,
                    )
                  : NutritionGoalScheduleRuntimeCopy.formatGoalSummary(
                      locale: Localizations.localeOf(context),
                      calories: target.calories,
                      carbs: target.carbsGrams,
                      protein: target.proteinGrams,
                      fat: target.fatGrams,
                    ),
            ].join(' · '),
    ),
    trailing: locked
        ? const Icon(Icons.lock_outline_rounded)
        : isSaving || isLoading
        ? const SizedBox.square(dimension: 20, child: BilFeatureWelcomeStatus())
        : const BilNavigationFeedback(child: Icon(Icons.chevron_right_rounded)),
    onTap: onTap,
  );

  Future<(bool, NutritionGoalTarget?)> _edit(
    BuildContext context,
    NutritionGoalTarget? initial,
    bool Function() isCurrent,
    bool usesDefault, {
    required bool customTarget,
  }) async {
    var inPercent = false;
    var basis = initial;
    String? error;
    List<double?> basisNumbers() {
      final target = basis;
      if (target == null) return const [null, null, null, null];
      return [
        target.calories,
        if (inPercent) ...[
          target.carbsPercent,
          target.proteinPercent,
          target.fatPercent,
        ] else ...[
          target.carbsGrams,
          target.proteinGrams,
          target.fatGrams,
        ],
      ];
    }

    List<String> formattedBasis() => [
      for (final number in basisNumbers())
        number == null ? '' : _editableGoalNumber(context, number),
    ];
    var shown = formattedBasis();
    final values = [
      for (final text in shown) TextEditingController(text: text),
    ];
    NutritionGoalTarget? readDraft() {
      error = null;
      if (basis != null &&
          values.indexed.every((entry) => entry.$2.text == shown[entry.$1])) {
        return basis;
      }
      final exact = basisNumbers();
      final numbers = <double>[];
      for (var i = 0; i < values.length; i++) {
        // A displayed rounded value retains its stored precision until edited.
        final number = values[i].text == shown[i]
            ? exact[i]
            : _parseGoalNumber(context, values[i].text);
        if (number == null ||
            !number.isFinite ||
            number < 0 ||
            (i == 0 && number <= 0)) {
          error = _text(
            context,
            NutritionGoalScheduleRuntimeCopy.enterValidNumbers,
          );
          return null;
        }
        numbers.add(number);
      }
      if (inPercent) {
        final target = NutritionGoalTarget(
          calories: numbers[0],
          carbsPercent: numbers[1],
          proteinPercent: numbers[2],
          fatPercent: numbers[3],
        );
        final sum =
            target.carbsPercent + target.proteinPercent + target.fatPercent;
        if (target.isValid && (sum - 100).abs() <= 1e-7) {
          return target;
        }
        error = _text(
          context,
          NutritionGoalScheduleRuntimeCopy.percentMustTotal,
        );
        return null;
      }
      try {
        final target = NutritionGoalTarget.fromGrams(
          calories: numbers[0],
          carbsGrams: numbers[1],
          proteinGrams: numbers[2],
          fatGrams: numbers[3],
        );
        if (target.isValid) return target;
      } on ArgumentError {
        // Keep the entered draft open with the explanatory gram-energy error.
      }
      error = _text(
        context,
        NutritionGoalScheduleRuntimeCopy.macroGramsMustMatchCalories,
      );
      return null;
    }

    void switchUnit(bool percent) {
      if (percent == inPercent) return;
      if (basis == null &&
          values.skip(1).every((field) => field.text.trim().isEmpty)) {
        inPercent = percent;
        error = null;
        return;
      }
      final target = readDraft();
      if (target == null) return;
      basis = target;
      inPercent = percent;
      shown = formattedBasis();
      for (var i = 0; i < values.length; i++) {
        values[i].text = shown[i];
      }
    }

    final result = await showBilControllerDialog<(bool, NutritionGoalTarget?)>(
      context: context,
      controllers: values,
      builder: (dialogContext) {
        return Consumer(
          builder: (context, dialogRef, _) {
            dialogRef.watch(nutritionGoalOwnerVisitProvider);
            dialogRef.watch(nutritionGoalScheduleProvider);
            if (customTarget) {
              dialogRef.watch(verifiedSubscriptionAccessProvider);
              dialogRef.watch(diaryMealSlotsProvider);
              dialogRef.watch(selectedLogDateProvider);
            }
            if (usesDefault) {
              dialogRef.watch(defaultNutritionGoalTargetProvider);
            }
            final current = isCurrent();
            return StatefulBuilder(
              builder: (dialogContext, setDialogState) =>
                  BilPearlMaterialAlertDialog(
                    scrollable: true,
                    title: Text(
                      _text(context, NutritionGoalScheduleRuntimeCopy.editGoal),
                    ),
                    content: !current
                        ? Text(
                            _text(
                              context,
                              NutritionGoalScheduleRuntimeCopy.goalsUnavailable,
                            ),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Wrap(
                                spacing: 8,
                                children: [
                                  for (final unit in [false, true])
                                    ChoiceChip(
                                      key: ValueKey(
                                        unit
                                            ? 'schedule-percent'
                                            : 'schedule-grams',
                                      ),
                                      label: Text(
                                        _text(
                                          context,
                                          unit
                                              ? NutritionGoalScheduleRuntimeCopy
                                                    .percentMode
                                              : NutritionGoalScheduleRuntimeCopy
                                                    .gramsMode,
                                        ),
                                      ),
                                      selected: unit == inPercent,
                                      onSelected: (_) => setDialogState(
                                        () => switchUnit(unit),
                                      ),
                                    ),
                                ],
                              ),
                              for (final entry in <(String, int)>[
                                (NutritionGoalScheduleRuntimeCopy.calories, 0),
                                (
                                  inPercent
                                      ? NutritionGoalScheduleRuntimeCopy
                                            .carbohydratesPercent
                                      : NutritionGoalScheduleRuntimeCopy
                                            .carbohydratesGrams,
                                  1,
                                ),
                                (
                                  inPercent
                                      ? NutritionGoalScheduleRuntimeCopy
                                            .proteinPercent
                                      : NutritionGoalScheduleRuntimeCopy
                                            .proteinGrams,
                                  2,
                                ),
                                (
                                  inPercent
                                      ? NutritionGoalScheduleRuntimeCopy
                                            .fatPercent
                                      : NutritionGoalScheduleRuntimeCopy
                                            .fatGrams,
                                  3,
                                ),
                              ])
                                TextField(
                                  controller: values[entry.$2],
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: InputDecoration(
                                    labelText: _text(context, entry.$1),
                                  ),
                                ),
                              if (error != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(
                                    error!,
                                    style: TextStyle(
                                      color: Theme.of(
                                        dialogContext,
                                      ).colorScheme.error,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                    actions: [
                      TextButton(
                        onPressed: current
                            ? () => Navigator.pop(dialogContext, (true, null))
                            : null,
                        child: Text(
                          _text(
                            context,
                            NutritionGoalScheduleRuntimeCopy.useDefault,
                          ),
                        ),
                      ),
                      FilledButton(
                        onPressed: !current
                            ? null
                            : () {
                                if (!isCurrent()) return;
                                final target = readDraft();
                                if (target == null) {
                                  setDialogState(() {});
                                } else {
                                  Navigator.pop(dialogContext, (true, target));
                                }
                              },
                        child: Text(
                          _text(context, NutritionGoalScheduleRuntimeCopy.save),
                        ),
                      ),
                    ],
                  ),
            );
          },
        );
      },
    );
    return result ?? (false, null);
  }
}

bool _mayEditCustomGoals(SubscriptionState? access) =>
    access?.authority == EntitlementAuthority.verifiedServer &&
    access!.plan != CommercePlan.free &&
    access.grants(CommerceEntitlement.advancedIntelligence);

String _weekday(BuildContext context, int weekday) {
  final monday = DateTime(2026, 1, 5 + weekday - 1);
  return DateFormat(
    'EEEE',
    Localizations.localeOf(context).toLanguageTag(),
  ).format(monday);
}

String _text(BuildContext context, String source) =>
    NutritionGoalScheduleRuntimeCopy.text(
      source,
      Localizations.localeOf(context),
    );

String _editableGoalNumber(BuildContext context, num value) =>
    NumberFormat.decimalPatternDigits(
      locale: Localizations.localeOf(context).toLanguageTag(),
      decimalDigits: (value - value.round()).abs() < 0.005 ? 0 : 2,
    ).format(value);

double? _parseGoalNumber(BuildContext context, String source) {
  final value = source.trim();
  if (value.isEmpty) return null;
  final canonical = NutritionGoalSnapshot.parse(value);
  if (canonical != null) return canonical;
  final localized = NumberFormat.decimalPattern(
    Localizations.localeOf(context).toLanguageTag(),
  ).tryParse(value);
  return localized?.toDouble() ?? double.tryParse(value);
}

bool _sameGoal(NutritionGoalTarget initial, NutritionGoalTarget? current) =>
    current != null &&
    initial.calories == current.calories &&
    initial.carbsPercent == current.carbsPercent &&
    initial.proteinPercent == current.proteinPercent &&
    initial.fatPercent == current.fatPercent;
