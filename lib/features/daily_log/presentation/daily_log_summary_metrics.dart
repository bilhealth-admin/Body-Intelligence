part of 'daily_log_summary_widgets.dart';

class _MacroMetric extends StatelessWidget {
  const _MacroMetric({
    required this.color,
    required this.grams,
    required this.goal,
    required this.label,
    required this.nutrientKey,
    required this.loading,
    required this.mode,
    required this.energyShare,
  });

  final Color color;
  final double? grams;
  final double? goal;
  final String label;
  final String nutrientKey;
  final bool loading;
  final _DailyMacroMode mode;
  final double? energyShare;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unit = _summaryText(context, 'g');
    final isShare = mode == _DailyMacroMode.energyShare;
    final labelWithDot = Row(
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
      ],
    );
    final valueStyle = theme.textTheme.titleMedium?.copyWith(
      fontSize: 20,
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.onSurface,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        labelWithDot,
        const SizedBox(height: 6),
        PremiumNutritionGlass(
          compact: true,
          showLabel: false,
          compactLockIcon: true,
          child: isShare
              ? Text(
                  loading
                      ? '…'
                      : energyShare == null
                      ? '—'
                      : '${(energyShare! * 100).round()}%',
                  key: Key('daily-summary-$nutrientKey-energy-share'),
                  textDirection: TextDirection.ltr,
                  semanticsLabel: energyShare == null && !loading
                      ? context.strings.text('Unavailable')
                      : null,
                  style: valueStyle,
                )
              : _gramsWithGoal(context, unit: unit, valueStyle: valueStyle),
        ),
      ],
    );
  }

  Widget _gramsWithGoal(
    BuildContext context, {
    required String unit,
    required TextStyle? valueStyle,
  }) {
    final theme = Theme.of(context);
    final showRemaining = mode == _DailyMacroMode.gramsLeft;
    final target = goal != null && goal!.isFinite && goal! > 0 ? goal : null;
    final consumed = loading ? null : grams;
    final rawRatio = consumed == null || target == null
        ? null
        : consumed / target;
    final ratio = rawRatio?.isFinite == true ? rawRatio : null;
    final percent = ratio == null ? null : ratio * 100;
    final difference = consumed == null || target == null
        ? null
        : target - consumed;
    final over = difference != null && difference < 0;
    final absoluteDifference = difference?.abs();
    final amount = absoluteDifference == null
        ? null
        : absoluteDifference > 0 && absoluteDifference < 1
        ? (Directionality.of(context) == TextDirection.rtl
              ? '\u2068<1\u2069'
              : '<1')
        : formatDiaryMacroGrams(absoluteDifference);
    final status = loading
        ? '…'
        : consumed == null
        ? context.strings.text('Unavailable')
        : amount == null
        ? _summaryText(context, 'noMacroGoal')
        : '$amount $unit ${_summaryText(context, over ? 'over' : 'remaining')}';
    final eatenText = consumed == null ? '—' : formatDiaryMacroGrams(consumed);
    final targetText = target == null ? null : formatDiaryMacroGrams(target);
    final direction = Directionality.of(context);
    final displayUnit = direction == TextDirection.rtl
        ? '\u2068$unit\u2069'
        : unit;
    final warningInk = _summaryErrorInk(theme.colorScheme);
    final supportingStyle = theme.textTheme.bodySmall;
    final statusStyle = supportingStyle?.copyWith(
      color: over ? warningInk : theme.colorScheme.onSurfaceVariant,
    );
    final differenceLabel = _summaryText(context, over ? 'over' : 'remaining');
    final value = Text.rich(
      TextSpan(
        children: showRemaining
            ? [
                TextSpan(text: loading ? '…' : amount ?? '—'),
                if (amount != null)
                  TextSpan(text: ' $displayUnit', style: supportingStyle),
              ]
            : [
                TextSpan(text: eatenText),
                if (consumed != null)
                  TextSpan(text: ' $displayUnit', style: supportingStyle),
                if (targetText != null)
                  TextSpan(
                    text: consumed == null
                        ? ' / $targetText $displayUnit'
                        : ' / $targetText',
                    style: supportingStyle,
                  ),
              ],
      ),
      key: Key(
        'daily-summary-$nutrientKey-${showRemaining ? 'left' : 'grams'}',
      ),
      textDirection: TextDirection.ltr,
      style: over ? valueStyle?.copyWith(color: warningInk) : valueStyle,
    );
    final visibleValue = showRemaining || ratio == null
        ? Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              value,
              Text(
                showRemaining && amount != null ? differenceLabel : status,
                key: Key('daily-summary-$nutrientKey-status'),
                style: statusStyle,
              ),
            ],
          )
        : value;
    final consumedLabel = context.strings.text('Consumed');
    final targetLabel = context.strings.text('Goal');
    // The compact row rounds grams. Use the exact difference for status,
    // and describe the calculation without equating rounded operands.
    final formula = over
        ? '$consumedLabel − $targetLabel'
        : '$targetLabel − $consumedLabel';

    return Semantics(
      key: Key('daily-summary-$nutrientKey-percent'),
      value: percent?.isFinite == true ? '${percent!.round()}%' : '—',
      hint: !showRemaining && ratio != null ? status : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (ratio == null)
            visibleValue
          else
            Tooltip(
              triggerMode: TooltipTriggerMode.tap,
              message:
                  '$label\n'
                  '$consumedLabel $eatenText $unit\n'
                  '$targetLabel $targetText $unit\n'
                  '$formula · $status',
              child: visibleValue,
            ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: ratio == null
                ? SizedBox(
                    height: 6,
                    width: double.infinity,
                    child: ColoredBox(
                      color: theme.colorScheme.surfaceContainerHighest,
                    ),
                  )
                : BilStripedProgress(
                    nutritionColors: true,
                    child: LinearProgressIndicator(
                      minHeight: 6,
                      value: ratio.clamp(0.0, 1.0).toDouble(),
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                      color: color,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _MacroEnergyTrack extends StatelessWidget {
  const _MacroEnergyTrack({required this.metrics});

  final List<_MacroMetric> metrics;

  @override
  Widget build(BuildContext context) {
    final segments = [
      for (final metric in metrics)
        if (metric.energyShare case final share?)
          (flex: (share * 10000).round(), color: metric.color),
    ];
    return ExcludeSemantics(
      child: ClipRRect(
        key: const Key('daily-summary-macro-energy-track'),
        borderRadius: BorderRadius.circular(99),
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: SizedBox(
            height: 6,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final segment in segments)
                  if (segment.flex > 0)
                    Expanded(
                      flex: segment.flex,
                      child: ColoredBox(color: segment.color),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class NutrientMetric extends StatelessWidget {
  const NutrientMetric({
    super.key,
    required this.label,
    required this.value,
    required this.unit,
    this.compact = false,
    this.unknownAsDash = false,
  });

  final String label;
  final double? value;
  final String unit;
  final bool compact;
  final bool unknownAsDash;

  @override
  Widget build(BuildContext context) {
    final localizedUnit = _summaryText(context, unit);
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 220),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 6 : 11,
          vertical: compact ? 5 : 7,
        ),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              compact ? label : '$label · $localizedUnit',
              style: compact
                  ? Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    )
                  : null,
            ),
            const SizedBox(height: 4),
            if (compact)
              Wrap(
                spacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (value == null)
                    Semantics(
                      label: context.strings.text('Unavailable'),
                      child: const ExcludeSemantics(child: Text('—')),
                    )
                  else
                    PremiumNutritionGlass(
                      compact: true,
                      showLabel: false,
                      compactLockIcon: true,
                      child: Text(
                        value!.toStringAsFixed(1),
                        textDirection: TextDirection.ltr,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                      ),
                    ),
                  Text(
                    localizedUnit,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              )
            else if (value == null)
              Semantics(
                label: context.strings.text('Unavailable'),
                child: ExcludeSemantics(
                  child: Text(
                    unknownAsDash ? '—' : context.strings.text('Unavailable'),
                  ),
                ),
              )
            else
              PremiumNutritionGlass(
                compact: true,
                showLabel: false,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    value!.toStringAsFixed(1),
                    textDirection: TextDirection.ltr,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
