part of 'daily_log_page.dart';

class _NutritionFactRow extends StatelessWidget {
  const _NutritionFactRow({
    required this.label,
    required this.value,
    required this.unit,
  });

  final String label;
  final double value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final decimals = value.abs() >= 100 ? 0 : 1;
    final style = Theme.of(context).textTheme.bodyMedium;
    final amount = Directionality(
      key: ValueKey('daily-log-fact-amount-$label'),
      textDirection: TextDirection.ltr,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          PremiumNutritionGlass(
            compact: true,
            showLabel: false,
            child: Text(
              value.toStringAsFixed(decimals),
              style: style?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          Text(unit, style: style),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final caption = Text(label, style: style);
        if (MediaQuery.textScalerOf(context).scale(1) >= 1.35 ||
            constraints.maxWidth < 126) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [caption, const SizedBox(height: 3), amount],
          );
        }
        return Row(
          children: [
            Expanded(child: caption),
            const SizedBox(width: 8),
            amount,
          ],
        );
      },
    );
  }
}

class _NutritionFactsToggle extends StatelessWidget {
  const _NutritionFactsToggle({
    required this.locale,
    required this.expanded,
    required this.onPressed,
  });

  final String locale;
  final bool expanded;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = FoodPresentationLocalizer.label('nutritionFacts', locale);
    final title = Text(
      label,
      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
    );
    final hint = onPressed == null
        ? Text(
            FoodPresentationLocalizer.label('noAdditionalNutrients', locale),
            style: theme.textTheme.bodySmall,
          )
        : null;
    final chevron = Icon(
      expanded
          ? Icons.keyboard_arrow_up_rounded
          : Icons.keyboard_arrow_down_rounded,
    );
    const toggleKey = Key('daily-log-nutrition-facts');
    return Semantics(
      button: onPressed != null,
      expanded: onPressed == null ? null : expanded,
      label: label,
      child: Material(
        type: MaterialType.transparency,
        child: MediaQuery.textScalerOf(context).scale(1) >= 1.35
            ? InkWell(
                key: toggleKey,
                onTap: onPressed,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [title, if (hint != null) hint],
                        ),
                      ),
                      if (onPressed != null) ...[
                        const SizedBox(width: 4),
                        chevron,
                      ],
                    ],
                  ),
                ),
              )
            : ListTile(
                key: toggleKey,
                minTileHeight: 56,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                leading: const BilSemanticIconBadge(
                  kind: BilSemanticIconKind.verifiedFood,
                ),
                title: title,
                subtitle: hint,
                trailing: onPressed == null
                    ? null
                    : BilNavigationFeedback(child: chevron),
                onTap: onPressed,
              ),
      ),
    );
  }
}
