part of 'weekly_report_page.dart';

class _Food extends ConsumerStatefulWidget {
  const _Food({required this.report});
  final WeeklyReportSnapshot report;

  @override
  ConsumerState<_Food> createState() => _FoodState();
}

class _FoodState extends ConsumerState<_Food> {
  String? saved;
  bool loadingFeedback = true;
  bool savingFeedback = false;
  bool feedbackError = false;
  String? failedFeedbackChoice;

  String get _feedbackKey =>
      'weekly_report_feedback_${widget.report.days.isEmpty ? 'empty' : widget.report.days.last.dayKey}';

  @override
  void initState() {
    super.initState();
    _loadFeedback();
  }

  Future<void> _loadFeedback() async {
    if (mounted) {
      setState(() {
        loadingFeedback = true;
        feedbackError = false;
        failedFeedbackChoice = null;
      });
    }
    try {
      final value = await ref
          .read(preferencesRepositoryProvider)
          .get(_feedbackKey);
      if (mounted) setState(() => saved = value);
    } catch (_) {
      if (mounted) setState(() => feedbackError = true);
    } finally {
      if (mounted) setState(() => loadingFeedback = false);
    }
  }

  Future<void> _saveFeedback(String value) async {
    if (savingFeedback || loadingFeedback) return;
    setState(() {
      savingFeedback = true;
      feedbackError = false;
      failedFeedbackChoice = null;
    });
    try {
      await ref.read(preferencesRepositoryProvider).set(_feedbackKey, value);
      if (mounted) setState(() => saved = value);
    } catch (_) {
      if (mounted) {
        setState(() {
          feedbackError = true;
          failedFeedbackChoice = value;
        });
      }
    } finally {
      if (mounted) setState(() => savingFeedback = false);
    }
  }

  int _count(List<String> words) => widget.report.foodCategoryCounts.entries
      .where((entry) => words.any(entry.key.contains))
      .fold(0, (sum, entry) => sum + entry.value);

  @override
  Widget build(BuildContext context) {
    final dietaryPreferences = ref.watch(dietaryPreferencesProvider).value;
    final rows = <_FoodSignal>[
      _FoodSignal(
        label: _t(context, 'vegetables'),
        count: _count(['vegetable', '\u062e\u0636\u0631']),
        description: _weeklySurfaceText(
          context,
          'Plants packed with vitamins, minerals and antioxidants.',
        ),
        color: const Color(0xFF2E9B72),
        icon: Icons.eco_rounded,
      ),
      _FoodSignal(
        label: _t(context, 'fruit'),
        count: _count(['fruit', '\u0641\u0627\u0643\u0647']),
        description: _weeklySurfaceText(
          context,
          'Fresh fruits add fiber, color and natural sweetness.',
        ),
        color: const Color(0xFFE05D67),
        icon: Icons.spa_rounded,
      ),
      _FoodSignal(
        label: _t(context, 'proteins'),
        count: _count([
          'protein',
          'meat',
          'egg',
          'fish',
          'legume',
          '\u0628\u0631\u0648\u062a\u064a\u0646',
          '\u0644\u062d\u0648\u0645',
        ]),
        description: _weeklySurfaceText(
          context,
          'Protein-rich foods help maintain and repair muscle.',
        ),
        color: const Color(0xFFF0A22E),
        icon: Icons.fitness_center_rounded,
      ),
      _FoodSignal(
        label: _t(context, 'snacks'),
        count: _count([
          'snack',
          'sweet',
          'dessert',
          '\u062d\u0644\u0648\u064a\u0627\u062a',
        ]),
        description: _weeklySurfaceText(
          context,
          'Snacks count too\u2014logging them makes the weekly picture honest.',
        ),
        color: const Color(0xFF3A87BE),
        icon: Icons.cookie_rounded,
      ),
      _FoodSignal(
        label: _t(context, 'alcohol'),
        count: _count(['alcohol', 'beer', 'wine', '\u0643\u062d\u0648\u0644']),
        description: _weeklySurfaceText(
          context,
          'Alcohol can affect sleep, hydration and recovery.',
        ),
        color: const Color(0xFF637A91),
        icon: Icons.water_drop_rounded,
      ),
    ];
    final evidencedRows = rows
        .where((row) => row.count > 0)
        .toList(growable: false);
    final theme = Theme.of(context);
    final secondaryStyle = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 14,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return _WeeklySurface(
      key: const Key('weekly-food-insights-hero'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WeeklySectionHeading(
            title: _t(context, 'food'),
            icon: Icons.restaurant_outlined,
          ),
          const SizedBox(height: 6),
          Text(_t(context, 'food_intro'), style: secondaryStyle),
          const SizedBox(height: 14),
          if (dietaryPreferences?.hasFoodSelectionConstraints == true) ...[
            Text(
              _weeklySurfaceText(
                context,
                'Food suggestions use your saved dietary pattern, requirements, and allergen exclusions. Logged-food totals remain unchanged.',
              ),
              key: const Key('weekly-dietary-preferences-boundary'),
              style: secondaryStyle,
            ),
            const SizedBox(height: 12),
          ],
          if (evidencedRows.isEmpty)
            _FoodSignalsEmptyState(
              message: _t(context, 'frequent_empty_action'),
            )
          else ...[
            Text(
              _t(context, 'logged'),
              style: theme.textTheme.titleSmall?.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            _FoodCompositionStrip(rows: evidencedRows),
            const SizedBox(height: 4),
            Column(
              key: const Key('weekly-food-signal-grid'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < evidencedRows.length; index++) ...[
                  if (index > 0)
                    Divider(height: 1, color: theme.colorScheme.outlineVariant),
                  _FoodSignalRow(
                    key: Key(
                      'weekly-food-category-${rows.indexOf(evidencedRows[index])}',
                    ),
                    signal: evidencedRows[index],
                  ),
                ],
              ],
            ),
          ],
          Divider(height: 24, color: theme.colorScheme.outlineVariant),
          _FoodFeedbackPanel(
            saved: saved,
            loading: loadingFeedback,
            saving: savingFeedback,
            hasError: feedbackError,
            onRetry: failedFeedbackChoice == null
                ? _loadFeedback
                : () => _saveFeedback(failedFeedbackChoice!),
            onSave: _saveFeedback,
          ),
        ],
      ),
    );
  }
}

@immutable
class _FoodSignal {
  const _FoodSignal({
    required this.label,
    required this.count,
    required this.description,
    required this.color,
    required this.icon,
  });

  final String label;
  final int count;
  final String description;
  final Color color;
  final IconData icon;
}

class _FoodSignalsEmptyState extends StatelessWidget {
  const _FoodSignalsEmptyState({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: const Key('weekly-food-insights-empty'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        message,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontSize: 14,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _FoodCompositionStrip extends StatelessWidget {
  const _FoodCompositionStrip({required this.rows});
  final List<_FoodSignal> rows;

  @override
  Widget build(BuildContext context) => Semantics(
    label: _t(context, 'logged'),
    child: Container(
      key: const Key('weekly-food-composition-strip'),
      height: 6,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(99)),
      child: Row(
        children: [
          for (final row in rows)
            Expanded(
              flex: row.count,
              child: ColoredBox(color: row.color),
            ),
        ],
      ),
    ),
  );
}

class _FoodSignalRow extends StatelessWidget {
  const _FoodSignalRow({super.key, required this.signal});

  final _FoodSignal signal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final count = MaterialLocalizations.of(context).formatDecimal(signal.count);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(signal.icon, size: 20, color: colors.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    signal.label,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    signal.description,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 28),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: colors.secondaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    count,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontSize: 14,
                      color: colors.onSecondaryContainer,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FoodFeedbackPanel extends StatelessWidget {
  const _FoodFeedbackPanel({
    required this.saved,
    required this.loading,
    required this.saving,
    required this.hasError,
    required this.onRetry,
    required this.onSave,
  });

  final String? saved;
  final bool loading;
  final bool saving;
  final bool hasError;
  final VoidCallback onRetry;
  final ValueChanged<String> onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const Key('weekly-food-feedback-panel'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          saved == null ? _t(context, 'helpful') : _t(context, 'saved'),
          style: theme.textTheme.titleSmall?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: 6),
          Text(
            _t(context, 'feedback_error'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
          TextButton(
            key: const Key('weekly-food-feedback-retry'),
            onPressed: saving ? null : onRetry,
            child: Text(context.strings.text('Retry')),
          ),
        ],
        const SizedBox(height: 6),
        Wrap(
          key: const Key('weekly-food-feedback-actions'),
          spacing: 6,
          runSpacing: 4,
          children: [
            IconButton.outlined(
              key: const Key('weekly-food-feedback-up'),
              onPressed: loading || saving ? null : () => onSave('up'),
              tooltip: _t(context, 'helpful_action'),
              isSelected: saved == 'up',
              icon: const Icon(Icons.thumb_up_outlined),
              selectedIcon: const Icon(Icons.thumb_up_rounded),
            ),
            IconButton.outlined(
              key: const Key('weekly-food-feedback-down'),
              onPressed: loading || saving ? null : () => onSave('down'),
              tooltip: _t(context, 'not_helpful_action'),
              isSelected: saved == 'down',
              icon: const Icon(Icons.thumb_down_outlined),
              selectedIcon: const Icon(Icons.thumb_down_rounded),
            ),
          ],
        ),
      ],
    );
  }
}
