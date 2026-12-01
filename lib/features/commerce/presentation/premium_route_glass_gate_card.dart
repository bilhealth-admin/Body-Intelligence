part of 'premium_route_glass_gate.dart';

final class _PremiumGateContent {
  const _PremiumGateContent({
    required this.title,
    required this.body,
    required this.benefits,
  });

  final String title;
  final String body;
  final List<String> benefits;
}

class _PremiumGateCard extends StatelessWidget {
  const _PremiumGateCard({
    required this.feature,
    required this.tier,
    required this.title,
    required this.body,
    required this.benefits,
    required this.action,
    required this.secondaryAction,
    required this.loading,
    required this.compact,
    required this.isDark,
    required this.onPressed,
    required this.onSecondaryPressed,
  });

  final PremiumGateFeature feature;
  final String tier;
  final String title;
  final String body;
  final List<String> benefits;
  final String action;
  final String? secondaryAction;
  final bool loading;
  final bool compact;
  final bool isDark;
  final VoidCallback? onPressed;
  final VoidCallback? onSecondaryPressed;

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.highContrastOf(context);
    final ink = isDark ? Colors.white : BilFlagshipTokens.navy950;
    final secondary = isDark
        ? BilPearlFinish.darkSecondary
        : BilPearlFinish.lightSecondary;
    final border = highContrast
        ? ink
        : isDark
        ? const Color(0xFF4E7A9B)
        : const Color(0xFFB9D6E9);
    final accent = isDark ? const Color(0xFF96D6FF) : const Color(0xFF075D9E);
    final featureIcon = switch (feature) {
      PremiumGateFeature.decisionMemory => Icons.history_rounded,
      PremiumGateFeature.personalPlan => Icons.assignment_outlined,
      PremiumGateFeature.experiments => Icons.science_outlined,
      PremiumGateFeature.bodyMeasurements => Icons.straighten_rounded,
      PremiumGateFeature.nutritionPrograms => Icons.tune_rounded,
      PremiumGateFeature.weeklyReport => Icons.calendar_view_week_outlined,
      PremiumGateFeature.nutritionAnalytics => Icons.bar_chart_rounded,
      PremiumGateFeature.workoutLibrary => Icons.fitness_center_rounded,
      PremiumGateFeature.recipeLibrary => Icons.menu_book_outlined,
      PremiumGateFeature.recipeImport => Icons.playlist_add_rounded,
      PremiumGateFeature.mealPlanner => Icons.event_note_outlined,
      PremiumGateFeature.contentPacks => Icons.layers_outlined,
      PremiumGateFeature.fasting => Icons.timer_outlined,
      PremiumGateFeature.sleep => Icons.bedtime_outlined,
      PremiumGateFeature.community => Icons.groups_outlined,
      PremiumGateFeature.premium ||
      PremiumGateFeature.aiCoach => Icons.workspace_premium_outlined,
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: DecoratedBox(
        key: const ValueKey('premium-feature-blue-glass'),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(30),
            bottom: Radius.circular(20),
          ),
          border: Border.all(color: border, width: highContrast ? 2 : 1),
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: isDark
                ? const [Color(0xFF1D3E5A), Color(0xFF102438)]
                : const [Colors.white, Color(0xFFEAF5FE)],
          ),
          boxShadow: highContrast ? const [] : BilFlagshipTokens.shadowFloating,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 22 : 26,
            compact ? 22 : 27,
            compact ? 22 : 26,
            compact ? 20 : 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (feature == PremiumGateFeature.aiCoach)
                    Container(
                      width: compact ? 54 : 60,
                      height: compact ? 54 : 60,
                      padding: const EdgeInsets.all(2),
                      decoration: const BoxDecoration(
                        color: Color(0xFFC8F3FF),
                        shape: BoxShape.circle,
                      ),
                      child: const ClipOval(child: BilCoachPortrait()),
                    )
                  else
                    Container(
                      width: compact ? 50 : 56,
                      height: compact ? 50 : 56,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(17),
                        border: Border.all(color: border),
                        color: accent.withValues(alpha: .08),
                      ),
                      child: Icon(featureIcon, size: 27, color: accent),
                    ),
                  const SizedBox(width: 15),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tier,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: accent,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          title,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                color: ink,
                                fontWeight: FontWeight.w700,
                                height: 1.2,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: compact ? 16 : 20),
              Text(
                body,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: secondary,
                  height: 1.55,
                ),
              ),
              SizedBox(height: compact ? 14 : 18),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final benefit in benefits)
                    _PremiumFeatureBenefit(
                      label: benefit,
                      ink: ink,
                      accent: accent,
                    ),
                ],
              ),
              SizedBox(height: compact ? 18 : 24),
              _PremiumFeatureAction(
                label: action,
                loading: loading,
                onPressed: onPressed,
              ),
              if (secondaryAction != null && onSecondaryPressed != null) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: onSecondaryPressed,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    foregroundColor: accent,
                    side: BorderSide(color: border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(17),
                    ),
                  ),
                  icon: const Icon(Icons.restaurant_menu_rounded, size: 20),
                  label: Text(secondaryAction!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
