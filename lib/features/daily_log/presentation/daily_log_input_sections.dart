import '../../../shared/widgets/bil_pearl_feature_welcome.dart';
import 'package:body_intelligence_log/shared/widgets/bil_crystal_expansion_indicator.dart';
import '../../../shared/widgets/bil_navigation_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../app/localization/bil_locale_policy.dart';
import '../../../app/localization/runtime_copy.dart';
import '../../../app/theme/bil_semantic_icons.dart';
import '../../../app/theme/premium_design_tokens.dart';
import '../../../data/database/app_database.dart';
import '../../../shared/widgets/actionable_error_state.dart';
import '../../../shared/widgets/premium_surface.dart';
import '../water_volume_unit.dart';
import 'daily_log_secondary_arrow.dart';
import 'daily_logged_workout_list.dart';

part 'daily_log_input_copy.dart';
part 'daily_log_water_artwork.dart';
part 'daily_log_exercise_section.dart';

class DailyWaterEmptyState extends StatelessWidget {
  const DailyWaterEmptyState({super.key, required this.onAdd});

  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      key: const Key('daily-water-empty'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _WaterArtwork(
                key: Key('daily-water-empty-art'),
                illustrationSize: Size.square(112),
              ),
              const SizedBox(height: 16),
              Semantics(
                header: true,
                child: Text(
                  _inputText('No water logged yet', 'لم يُسجّل ماء بعد'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('daily-water-empty-add'),
                onPressed: onAdd,
                style: FilledButton.styleFrom(minimumSize: const Size(176, 52)),
                child: Text(
                  _inputText('Add water', 'إضافة ماء'),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DailyWaterSection extends StatelessWidget {
  const DailyWaterSection({
    super.key,
    required this.arabic,
    required this.controller,
    required this.entries,
    required this.saving,
    required this.unit,
    required this.onUnitChanged,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
    required this.onRetry,
  });

  final bool arabic;
  final TextEditingController controller;
  final AsyncValue<List<WaterEntry>> entries;
  final bool saving;
  final WaterVolumeUnit unit;
  final ValueChanged<WaterVolumeUnit> onUnitChanged;
  final Future<void> Function([int? amount]) onAdd;
  final Future<void> Function(WaterEntry) onEdit;
  final Future<void> Function(int) onDelete;
  final VoidCallback onRetry;

  String tr(String en, String ar) => _inputText(en, ar);

  String _unitLabel(WaterVolumeUnit value) => switch (value) {
    WaterVolumeUnit.milliliters => tr('ml', 'مل'),
    WaterVolumeUnit.liters => tr('L', 'لتر'),
    WaterVolumeUnit.usFluidOunces => tr('US fl oz', 'أونصة سائلة أمريكية'),
  };

  String _amountLabel() => switch (unit) {
    WaterVolumeUnit.milliliters => tr('Water amount (ml)', 'كمية الماء (مل)'),
    WaterVolumeUnit.liters => tr('Water amount (L)', 'كمية الماء (لتر)'),
    WaterVolumeUnit.usFluidOunces => tr(
      'Water amount (US fl oz)',
      'كمية الماء (أونصة سائلة أمريكية)',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final unitLabel = _unitLabel(unit);
    final largeText = MediaQuery.textScalerOf(context).scale(1) >= 1.35;
    final amountField = Padding(
      padding: EdgeInsets.only(bottom: largeText ? 0 : 14),
      child: TextField(
        controller: controller,
        enabled: !saving,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: _amountLabel(),
          border: const OutlineInputBorder(),
        ),
      ),
    );
    final addButton = FilledButton.tonalIcon(
      key: const Key('daily_log_add_water_action'),
      onPressed: saving ? null : () => onAdd(),
      icon: saving
          ? const SizedBox.square(
              dimension: 18,
              child: BilFeatureWelcomeStatus(),
            )
          : BilNavigationFeedback(
              child: Icon(
                BilSemanticIcons.spec(
                  BilSemanticIconKind.water,
                ).iconFor(Theme.of(context).platform),
              ),
            ),
      label: Text(tr('Add water', 'إضافة ماء')),
    );
    return PremiumSurface(
      key: const Key('daily-log-water-section'),
      padding: PremiumDesignTokens.cardPaddingLarge,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _WaterArtwork(
                key: Key('daily-water-entry-art'),
                grouped: true,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tr('Water', 'الماء'),
                  style: PremiumDesignTokens.cardHeading(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: PremiumDesignTokens.spaceSm),
          Semantics(
            label: tr('Water unit', 'وحدة الماء'),
            child: DropdownButton<WaterVolumeUnit>(
              key: const Key('daily-log-water-unit'),
              value: unit,
              isExpanded: true,
              items: [
                for (final value in WaterVolumeUnit.values)
                  DropdownMenuItem(
                    value: value,
                    child: Text(_unitLabel(value)),
                  ),
              ],
              onChanged: saving
                  ? null
                  : (value) {
                      if (value != null) onUnitChanged(value);
                    },
            ),
          ),
          if (largeText) ...[
            amountField,
            const SizedBox(height: 10),
            addButton,
            const SizedBox(height: 12),
          ] else
            Row(
              children: [
                Expanded(child: amountField),
                const SizedBox(width: 8),
                addButton,
              ],
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final amount in unit.presets)
                ActionChip(
                  backgroundColor: Theme.of(context).colorScheme.surface,
                  side: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                  avatar: BilNavigationFeedback(
                    child: Icon(
                      BilSemanticIcons.spec(
                        BilSemanticIconKind.water,
                      ).iconFor(Theme.of(context).platform),
                      size: 18,
                    ),
                  ),
                  label: Text(
                    '+${unit.formatAmount(amount, locale)} $unitLabel',
                  ),
                  onPressed: saving
                      ? null
                      : () => onAdd(unit.toMilliliters(amount)!),
                ),
            ],
          ),
          const SizedBox(height: PremiumDesignTokens.spaceSm),
          entries.when(
            data: (rows) => rows.isEmpty
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${tr('Water total', 'إجمالي الماء')}: '
                        '${unit.formatMilliliters(rows.fold<int>(0, (sum, row) => sum + row.amountMl), locale)} $unitLabel',
                      ),
                      for (final entry in rows)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: BilSemanticIconBadge(
                            kind: BilSemanticIconKind.water,
                            size: 34,
                            iconSize: 19,
                          ),
                          title: Text(
                            '${unit.formatMilliliters(entry.amountMl, locale)} $unitLabel',
                          ),
                          subtitle: Text(
                            '${entry.occurredAt.hour.toString().padLeft(2, '0')}:${entry.occurredAt.minute.toString().padLeft(2, '0')}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                key: ValueKey('daily-water-edit-${entry.id}'),
                                tooltip: tr('Edit', 'تعديل'),
                                onPressed: saving ? null : () => onEdit(entry),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                              IconButton(
                                tooltip: tr(
                                  'Remove water entry',
                                  'حذف تسجيل الماء',
                                ),
                                onPressed: saving
                                    ? null
                                    : () => onDelete(entry.id),
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
            loading: () => const BilFeatureWelcomeStatus(),
            error: (_, _) => ActionableErrorState(
              title: tr('Water data unavailable', 'بيانات الماء غير متاحة'),
              onRetry: onRetry,
            ),
          ),
        ],
      ),
    );
  }
}

class DailyWaterShortcut extends StatelessWidget {
  const DailyWaterShortcut({
    super.key,
    required this.entries,
    required this.onTap,
    this.embedded = false,
  });

  final AsyncValue<List<WaterEntry>> entries;
  final VoidCallback onTap;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final unit = _inputText('ml', 'مل');
    final subtitle = entries.when(
      data: (rows) {
        final total = rows.fold<int>(0, (sum, row) => sum + row.amountMl);
        return rows.isEmpty
            ? _inputText('No water logged yet', 'لم يُسجّل ماء بعد')
            : '${MaterialLocalizations.of(context).formatDecimal(total)} $unit';
      },
      loading: () => _inputText('Loading water…', 'جارٍ تحميل الماء…'),
      error: (_, _) =>
          _inputText('Water data unavailable', 'بيانات الماء غير متاحة'),
    );
    final tile = ListTile(
      minTileHeight: embedded ? 64 : 82,
      contentPadding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: embedded ? 2 : 6,
      ),
      horizontalTitleGap: 12,
      leading: const _WaterArtwork(key: Key('daily-water-shortcut-art')),
      title: Text(
        _inputText('Water', 'الماء'),
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontSize: embedded ? 16 : 18,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        subtitle,
        key: const Key('daily-log-water-shortcut-status'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: embedded
          ? const Icon(Icons.chevron_right_rounded, size: 18)
          : const DailyLogSecondaryArrow(
              child: Icon(Icons.chevron_right_rounded),
            ),
      onTap: onTap,
    );
    return embedded
        ? KeyedSubtree(key: const Key('daily-log-water-shortcut'), child: tile)
        : PremiumSurface(
            key: const Key('daily-log-water-shortcut'),
            padding: EdgeInsets.zero,
            child: tile,
          );
  }
}

class DailyBodyContextSection extends StatelessWidget {
  const DailyBodyContextSection({
    super.key,
    required this.arabic,
    required this.options,
    required this.selected,
    required this.otherController,
    required this.dailyNoteController,
    required this.labelFor,
    required this.onToggle,
    required this.onOtherChanged,
    required this.onDailyNoteChanged,
  });

  final bool arabic;
  final List<String> options;
  final Set<String> selected;
  final TextEditingController otherController;
  final TextEditingController dailyNoteController;
  final String Function(String option) labelFor;
  final void Function(String option, bool selected) onToggle;
  final VoidCallback onOtherChanged;
  final VoidCallback onDailyNoteChanged;

  String tr(String en, String ar) => _inputText(en, ar);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PremiumSurface(
      key: const Key('daily-log-body-context'),
      padding: PremiumDesignTokens.cardPaddingLarge,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Body context', 'سياق الجسم'),
            style: PremiumDesignTokens.cardHeading(context),
          ),
          const SizedBox(height: 4),
          Text(
            tr(
              'Select anything that may help explain today’s measurements.',
              'اختر ما قد يساعد في تفسير قياسات اليوم.',
            ),
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: PremiumDesignTokens.spaceSm),
          TextField(
            key: const Key('daily-log-note-field'),
            controller: dailyNoteController,
            maxLines: 3,
            onChanged: (_) => onDailyNoteChanged(),
            decoration: InputDecoration(
              labelText: tr('Private daily note', 'ملاحظة يومية خاصة'),
              hintText: tr('How did today feel?', 'كيف كان شعورك اليوم؟'),
              prefixIcon: const Icon(Icons.edit_note_rounded),
            ),
          ),
          const SizedBox(height: PremiumDesignTokens.spaceSm),
          ExpansionTile(
            key: const Key('body-context-options-expansion'),
            initiallyExpanded: selected.isNotEmpty,
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 4),
            leading: CircleAvatar(
              backgroundColor: scheme.primaryContainer,
              child: Icon(Icons.auto_awesome_rounded, color: scheme.primary),
            ),
            title: Text(tr('Add body context', 'أضف سياق الجسم')),
            subtitle: Text(
              selected.isEmpty
                  ? tr('Optional', 'اختياري')
                  : tr(
                      '${selected.length} selected',
                      'تم اختيار ${selected.length}',
                    ),
            ),

            trailing: const BilCrystalExpansionIndicator(),
            children: [
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: options.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  childAspectRatio: 1.55,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemBuilder: (context, index) {
                  final option = options[index];
                  final active = selected.contains(option);
                  return _BodyContextTile(
                    key: Key('body-context-$option'),
                    option: option,
                    label: labelFor(option),
                    selected: active,
                    onTap: () => onToggle(option, !active),
                  );
                },
              ),
            ],
          ),
          if (selected.contains('other')) ...[
            const SizedBox(height: PremiumDesignTokens.spaceSm),
            TextField(
              key: const Key('body-context-other-field'),
              controller: otherController,
              maxLines: 2,
              onChanged: (_) => onOtherChanged(),
              decoration: InputDecoration(
                labelText: tr('Other context', 'سياق آخر'),
                hintText: tr(
                  'Add a short optional note',
                  'أضف ملاحظة قصيرة اختيارية',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BodyContextTile extends StatelessWidget {
  const _BodyContextTile({
    super.key,
    required this.option,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String option;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  String? get imageAsset => switch (option) {
    'greatSleep' => 'assets/images/daily_context/great_sleep_v1.png',
    'poorSleep' => 'assets/images/daily_context/poor_sleep_v1.png',
    'travel' => 'assets/images/daily_context/travel_v1.png',
    'fasting' => 'assets/images/daily_context/fasting_v1.png',
    'highSodiumMeal' => 'assets/images/daily_context/high_sodium_meal_v1.png',
    'hardWorkout' => 'assets/images/daily_context/hard_workout_v1.png',
    'psychologicalStress' =>
      'assets/images/daily_context/psychological_stress_v1.png',
    'illnessSymptoms' => 'assets/images/daily_context/illness_symptoms_v1.png',
    'medication' => 'assets/images/daily_context/medication_v1.png',
    'lessWater' => 'assets/images/daily_context/less_water_v1.png',
    'moreWater' => 'assets/images/daily_context/more_water_v1.png',
    'constipation' => 'assets/images/daily_context/constipation_v1.png',
    'nothingNotable' => 'assets/images/daily_context/nothing_notable_v1.png',
    'other' => 'assets/images/daily_context/other_v1.png',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          width: selected ? 2 : 1,
          color: selected ? scheme.primary : scheme.outlineVariant,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (imageAsset case final asset?)
              Image.asset(
                asset,
                fit: BoxFit.cover,
                semanticLabel: label,
                errorBuilder: (_, _, _) => Center(
                  child: BilNavigationFeedback(
                    child: Icon(
                      bodyContextIcon(option),
                      size: 34,
                      color: scheme.primary,
                    ),
                  ),
                ),
              )
            else
              Center(
                child: BilNavigationFeedback(
                  child: Icon(
                    bodyContextIcon(option),
                    size: 34,
                    color: scheme.primary,
                  ),
                ),
              ),
            if (imageAsset != null)
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xCC07101D)],
                  ),
                ),
              ),
            PositionedDirectional(
              start: 10,
              end: 10,
              bottom: 9,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: imageAsset == null
                            ? scheme.onSurface
                            : Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (selected)
                    Icon(
                      Icons.check_circle_rounded,
                      color: scheme.primary,
                      size: 22,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

IconData bodyContextIcon(String value) => switch (value) {
  'poorSleep' => Icons.bedtime_outlined,
  'greatSleep' => Icons.hotel_class_outlined,
  'travel' => Icons.flight_outlined,
  'fasting' => Icons.nights_stay_outlined,
  'highSodiumMeal' => Icons.soup_kitchen_outlined,
  'hardWorkout' => Icons.fitness_center_outlined,
  'psychologicalStress' => Icons.psychology_outlined,
  'illnessSymptoms' => Icons.sick_outlined,
  'medication' => Icons.medication_outlined,
  'lessWater' => Icons.water_drop_outlined,
  'moreWater' => Icons.water_outlined,
  'constipation' => Icons.health_and_safety_outlined,
  'nothingNotable' => Icons.check_circle_outline,
  _ => Icons.more_horiz,
};
