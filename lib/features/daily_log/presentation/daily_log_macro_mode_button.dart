part of 'daily_log_summary_widgets.dart';

class _MacroModeButton extends StatelessWidget {
  const _MacroModeButton({
    required this.mode,
    required this.extent,
    required this.onPressed,
  });

  final _DailyMacroMode mode;
  final double extent;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final (key, label) = switch (mode) {
      _DailyMacroMode.energyShare => ('percent', 'macroEnergyShare'),
      _DailyMacroMode.grams => ('grams', 'macroEaten'),
      _DailyMacroMode.gramsLeft => ('left', 'macroLeft'),
    };
    final action = _summaryText(context, 'macroSwitch');
    final current = _summaryText(context, label);
    return Tooltip(
      message: '$action\n$current',
      excludeFromSemantics: true,
      child: Semantics(
        hint: action,
        label: current,
        child: IconButton(
          key: const Key('daily-summary-macro-mode-toggle'),
          alignment: Alignment.topCenter,
          padding: const EdgeInsets.only(top: 3),
          iconSize: 16,
          style: IconButton.styleFrom(
            fixedSize: Size.square(extent),
            minimumSize: Size.square(extent),
            visualDensity: VisualDensity.standard,
            foregroundColor: Theme.of(context).colorScheme.onSurface,
          ),
          onPressed: onPressed,
          icon: Icon(
            Icons.sync_alt_rounded,
            key: Key('daily-summary-macro-mode-$key'),
            size: 16,
          ),
        ),
      ),
    );
  }
}
