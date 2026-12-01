part of 'daily_log_input_sections.dart';

class DailyExerciseSection extends StatelessWidget {
  const DailyExerciseSection({
    super.key,
    required this.arabic,
    required this.controller,
    required this.onBrowseWorkouts,
    this.onNotesChanged,
    this.structuredExerciseNames = const <String>[],
    this.compact = false,
  });

  final bool arabic;
  final TextEditingController controller;
  final VoidCallback onBrowseWorkouts;
  final ValueChanged<String>? onNotesChanged;
  final List<String> structuredExerciseNames;
  final bool compact;

  String tr(String en, String ar) => _inputText(en, ar);

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(1) >= 1.35;
    final exerciseTitle = Row(
      children: [
        BilSemanticIconBadge(
          kind: BilSemanticIconKind.exercise,
          size: 36,
          iconSize: 20,
          shape: BoxShape.rectangle,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            tr('Exercise', 'التمرين'),
            style: PremiumDesignTokens.cardHeading(context),
          ),
        ),
      ],
    );
    final browseButton = TextButton.icon(
      onPressed: onBrowseWorkouts,
      icon: const Icon(Icons.explore_outlined),
      label: Text(tr('Browse workouts', 'استكشف التمارين')),
    );
    if (compact) {
      return ExpansionTile(
        key: const Key('daily-log-exercise-section'),
        minTileHeight: 64,
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        title: Text(
          tr('Exercise', 'التمرين'),
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (_, value, _) {
            final manual = value.text.trim();
            final summary = <String>[
              ...structuredExerciseNames,
              if (manual.isNotEmpty) manual.replaceAll('\n', ' · '),
            ];
            return Text(
              summary.isEmpty
                  ? tr('Browse workouts', 'استكشف التمارين')
                  : summary.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            );
          },
        ),
        shape: const Border(),
        collapsedShape: const Border(),
        childrenPadding: const EdgeInsets.all(16),

        trailing: const _DailyExerciseDisclosure(),
        children: [
          browseButton,
          const DailyLoggedWorkoutList(),
          TextField(
            key: const Key('daily-log-exercise-notes'),
            controller: controller,
            onChanged: onNotesChanged,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.newline,
            decoration: InputDecoration(
              labelText: structuredExerciseNames.isEmpty
                  ? tr('What did you do?', 'ما التمرين الذي أنجزته؟')
                  : tr('Optional note', 'ملاحظة اختيارية'),
            ),
          ),
        ],
      );
    }
    return PremiumSurface(
      key: const Key('daily-log-exercise-section'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (largeText) ...[
            exerciseTitle,
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: browseButton,
            ),
          ] else
            Row(
              children: [
                Expanded(child: exerciseTitle),
                browseButton,
              ],
            ),
          const SizedBox(height: PremiumDesignTokens.spaceSm),
          const DailyLoggedWorkoutList(),
          TextField(
            key: const Key('daily-log-exercise-notes'),
            controller: controller,
            onChanged: onNotesChanged,
            minLines: 1,
            maxLines: 4,
            textInputAction: TextInputAction.newline,
            decoration: InputDecoration(
              labelText: tr('What did you do?', 'ما التمرين الذي أنجزته؟'),
              hintText: tr(
                'Example: brisk walk · 30 min',
                'مثال: مشي سريع · 30 دقيقة',
              ),
              prefixIcon: const Icon(Icons.edit_note_rounded),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'Saved with this day. You can edit or clear it at any time.',
              'يُحفظ مع هذا اليوم، ويمكنك تعديله أو مسحه في أي وقت.',
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _DailyExerciseDisclosure extends StatelessWidget {
  const _DailyExerciseDisclosure();

  @override
  Widget build(BuildContext context) {
    final controller = ExpansibleController.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Theme.of(
                context,
              ).expansionTileTheme.expansionAnimationStyle?.duration ??
              const Duration(milliseconds: 200);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, child) => AnimatedRotation(
        turns: controller.isExpanded ? .5 : 0,
        duration: duration,
        curve: Curves.easeInOut,
        child: child,
      ),
      child: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
    );
  }
}
