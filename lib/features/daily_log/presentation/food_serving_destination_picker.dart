import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/localization/app_localizations.dart';

const foodServingDestinationDayCount = 7;

/// The selected diary day followed by its next six calendar days.
/// Calendar arithmetic keeps midnight stable across DST and month boundaries.
List<DateTime> foodServingDestinationDays(DateTime anchorDay) => List.generate(
  foodServingDestinationDayCount,
  (offset) => DateUtils.addDaysToDate(anchorDay, offset),
  growable: false,
);

class FoodServingDestinationPicker extends StatelessWidget {
  const FoodServingDestinationPicker({
    super.key,
    required this.anchorDay,
    required this.mealType,
    required this.mealLabels,
    required this.selectedDays,
    required this.onMealChanged,
    required this.onDaysChanged,
    this.lastSelectableDay,
  });

  final DateTime anchorDay;
  final String mealType;
  final Map<String, String> mealLabels;
  final Set<DateTime> selectedDays;
  final ValueChanged<String> onMealChanged;
  final ValueChanged<Set<DateTime>> onDaysChanged;
  final DateTime? lastSelectableDay;

  @override
  Widget build(BuildContext context) {
    final text = context.strings.text;
    final dateCopy = MaterialLocalizations.of(context);
    final weekday = DateFormat.E(Localizations.localeOf(context).toString());
    final theme = Theme.of(context);
    final days = foodServingDestinationDays(anchorDay);
    final last = lastSelectableDay;
    bool eligible(DateTime day) =>
        last == null || !day.isAfter(DateUtils.dateOnly(last));
    final selected = selectedDays.map(DateUtils.dateOnly).toSet()
      ..retainWhere((day) => days.contains(day) && eligible(day));
    if (selected.isEmpty && eligible(days.first)) selected.add(days.first);

    void toggle(DateTime day) {
      if (!eligible(day)) return;
      if (selected.contains(day)) {
        if (selected.length == 1) return;
        selected.remove(day);
      } else {
        selected.add(day);
      }
      onDaysChanged(Set.unmodifiable(days.where(selected.contains)));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InputDecorator(
          decoration: InputDecoration(labelText: text('Meal')),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: const Key('food-serving-meal-picker'),
              value: mealLabels.containsKey(mealType) ? mealType : null,
              isExpanded: true,
              itemHeight: null,
              items: [
                for (final MapEntry(key: type, value: label)
                    in mealLabels.entries)
                  DropdownMenuItem(value: type, child: Text(label)),
              ],
              onChanged: (type) {
                if (type != null && type != mealType) onMealChanged(type);
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(text('Date'), style: theme.textTheme.labelLarge),
        const SizedBox(height: 4),
        SingleChildScrollView(
          key: const Key('food-serving-day-strip'),
          scrollDirection: Axis.horizontal,
          primary: false,
          child: Row(
            spacing: 6,
            children: [
              for (final (index, day) in days.indexed)
                _ServingDayButton(
                  key: Key('food-serving-day-$index'),
                  dayLabel: weekday.format(day),
                  numberLabel: dateCopy.formatDecimal(day.day),
                  fullDate: dateCopy.formatFullDate(day),
                  selected: selected.contains(day),
                  onTap: eligible(day) ? () => toggle(day) : null,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ServingDayButton extends StatelessWidget {
  const _ServingDayButton({
    super.key,
    required this.dayLabel,
    required this.numberLabel,
    required this.fullDate,
    required this.selected,
    required this.onTap,
  });

  final String dayLabel;
  final String numberLabel;
  final String fullDate;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = selected ? scheme.onPrimaryContainer : scheme.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: fullDate,
      onTap: onTap,
      excludeSemantics: true,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 52),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          visualDensity: VisualDensity.standard,
          foregroundColor: foreground,
          backgroundColor: selected ? scheme.primaryContainer : scheme.surface,
          side: BorderSide(color: selected ? scheme.primary : scheme.outline),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(dayLabel, style: theme.textTheme.labelMedium),
            Text(
              numberLabel,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
