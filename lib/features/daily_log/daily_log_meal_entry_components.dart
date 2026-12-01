part of 'daily_log_page.dart';

class _DiaryActionButton extends StatelessWidget {
  const _DiaryActionButton({
    super.key,
    required this.kind,
    required this.label,
    required this.onPressed,
  });

  final BilSemanticIconKind kind;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                BilNavigationFeedback(
                  child: Icon(
                    BilSemanticIcons.spec(kind).icon,
                    size: 20,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontSize: 14,
                      color: scheme.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FoodMacroValue extends StatelessWidget {
  const _FoodMacroValue({
    required this.id,
    required this.label,
    required this.value,
    required this.color,
    required this.useFullRow,
  });

  final String id;
  final String label;
  final double? value;
  final Color color;
  final bool useFullRow;

  @override
  Widget build(BuildContext context) {
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final format = intl.NumberFormat.decimalPattern(locale)
      ..maximumFractionDigits = 1;
    final grams = value;
    final amount = grams == null || !grams.isFinite || grams < 0
        ? '—'
        : grams > 0 && grams < .1
        ? '<${format.format(.1)}'
        : format.format(grams);
    final amountView = PremiumNutritionGlass(
      compact: true,
      showLabel: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: useFullRow ? 48 : 0),
        child: Text(
          amount,
          textDirection: TextDirection.ltr,
          textAlign: useFullRow ? TextAlign.end : TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: color,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
    final caption = Text(
      '$label · ${FoodPresentationLocalizer.servingUnit('g', locale)}',
      key: ValueKey('daily-log-food-macro-label-$id'),
      textAlign: useFullRow ? TextAlign.start : TextAlign.center,
      style: Theme.of(context).textTheme.labelSmall,
    );
    if (useFullRow) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            Expanded(flex: 3, child: caption),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: amountView,
              ),
            ),
          ],
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [amountView, const SizedBox(height: 2), caption],
    );
  }
}
