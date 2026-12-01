import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../app/theme/premium_design_tokens.dart';
import '../../../engine/daily_return_engine.dart';
import '../../../engine/data_honesty_engine.dart';
import '../../../shared/widgets/bil_navigation_feedback.dart';
import '../../../shared/widgets/premium_surface.dart';
import '../dashboard_five_locale_copy.dart';

/// Presentation-only placement supplied by the compact fitness group.
class DashboardDailyReturnLayout extends InheritedWidget {
  const DashboardDailyReturnLayout({
    super.key,
    required super.child,
    this.weightValue,
  });
  final String? weightValue;
  static DashboardDailyReturnLayout? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DashboardDailyReturnLayout>();
  @override
  bool updateShouldNotify(DashboardDailyReturnLayout oldWidget) =>
      weightValue != oldWidget.weightValue;
}

class DailyReturnCard extends StatelessWidget {
  const DailyReturnCard({
    super.key,
    required this.report,
    required this.changedSummary,
    required this.actionTitle,
    required this.actionReason,
    required this.missingEvidence,
    required this.onPrimaryAction,
    this.onWeightTap,
    this.onMealsTap,
    this.onWaterTap,
    this.onDismissRecommendation,
    this.onCorrectRecommendation,
    this.onRecommendationFeedback,
    this.recommendationTimeHorizon,
    this.alternativeExplanation,
  });

  final DailyReturnReport report;
  final String changedSummary;
  final String actionTitle;
  final String actionReason;
  final String missingEvidence;
  final VoidCallback? onPrimaryAction;
  final VoidCallback? onWeightTap;
  final VoidCallback? onMealsTap;
  final VoidCallback? onWaterTap;
  final VoidCallback? onDismissRecommendation;
  final VoidCallback? onCorrectRecommendation;
  final VoidCallback? onRecommendationFeedback;
  final String? recommendationTimeHorizon;
  final String? alternativeExplanation;

  @override
  Widget build(BuildContext context) {
    String tr(String en, String ar) => dashboardFiveLocaleText(en, ar);
    final compactLayout = DashboardDailyReturnLayout.of(context);
    // The fitness widget places its watch above the summaries at this scale.
    final largeText =
        compactLayout != null &&
        MediaQuery.textScalerOf(context).scale(1) > 1.35;
    final items = [
      _FollowDayCard(
        key: const Key('dashboard-summary-weight'),
        compact: compactLayout != null,
        largeText: largeText,
        value: report.hasWeight ? compactLayout?.weightValue : null,
        icon: Icons.monitor_weight_outlined,
        compactAccent: const Color(0xFF7045F4),
        label: tr('Weight', 'الوزن'),
        recorded: report.hasWeight,
        recordedText: tr('Today’s weight is recorded.', 'تم تسجيل وزن اليوم.'),
        missingText: tr(
          'Add a comparable weight when it suits you.',
          'أضف قياس وزن قابلًا للمقارنة عندما يناسبك.',
        ),
        onTap: onWeightTap,
      ),
      _FollowDayCard(
        key: const Key('dashboard-summary-meals'),
        compact: compactLayout != null,
        largeText: largeText,
        icon: Icons.restaurant_outlined,
        compactAccent: const Color(0xFFCB7A3B),
        label: tr('Meals', 'الوجبات'),
        recorded: report.hasMeals,
        recordedText: tr(
          'Today’s meals are contributing to your live totals.',
          'تسهم وجبات اليوم في إجمالياتك الحالية.',
        ),
        missingText: tr(
          'Record a meal to complete today’s nutrition picture.',
          'سجّل وجبة لاستكمال صورة تغذية اليوم.',
        ),
        onTap: onMealsTap,
      ),
      _FollowDayCard(
        key: const Key('dashboard-summary-water'),
        compact: compactLayout != null,
        largeText: largeText,
        icon: Icons.water_drop_outlined,
        compactAccent: const Color(0xFF165CF2),
        label: tr('Water', 'الماء'),
        recorded: report.hasWater,
        recordedText: tr(
          'Today’s hydration is recorded.',
          'تم تسجيل ترطيب اليوم.',
        ),
        missingText: tr(
          'Record water as you move through the day.',
          'سجّل الماء تدريجيًا خلال يومك.',
        ),
        onTap: onWaterTap,
      ),
    ];

    return Semantics(
      container: true,
      label: tr('Your Path Today', 'مسارك اليوم'),
      child: largeText
          ? _largeTextGroup(items)
          : compactLayout != null
          ? Align(
              alignment: Alignment.centerRight,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 120),
                child: IntrinsicWidth(
                  child: Column(
                    key: const Key('dashboard-fitness-summary-column'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < items.length; i++) ...[
                        items[i],
                        if (i != items.length - 1)
                          const SizedBox(height: PremiumDesignTokens.spaceXs),
                      ],
                    ],
                  ),
                ),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var index = 0; index < items.length; index++) ...[
                      Expanded(child: items[index]),
                      if (index != items.length - 1)
                        const SizedBox(width: PremiumDesignTokens.spaceXs),
                    ],
                  ],
                ),
              ],
            ),
    );
  }

  Widget _largeTextGroup(List<_FollowDayCard> items) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 6.0;
        final widths = [
          for (final item in items) item.largeTextMinimumWidth(context),
        ];
        bool fits(int start, int count) {
          final cardWidth = widths.skip(start).take(count).reduce(math.max);
          return cardWidth * count + gap * (count - 1) <= constraints.maxWidth;
        }

        final rows = switch ((fits(0, 3), fits(0, 2), fits(1, 2))) {
          (true, _, _) => [items],
          (_, true, _) => [
            items.sublist(0, 2),
            [items.last],
          ],
          (_, _, true) => [
            [items.first],
            items.sublist(1),
          ],
          _ => [
            for (final item in items) [item],
          ],
        };
        return Column(
          key: const Key('dashboard-fitness-summary-large-text'),
          children: [
            for (var index = 0; index < rows.length; index++) ...[
              if (index > 0) const SizedBox(height: gap),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (
                      var column = 0;
                      column < rows[index].length;
                      column++
                    ) ...[
                      if (column > 0) const SizedBox(width: gap),
                      Expanded(child: rows[index][column]),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  // Retained for backwards-compatible recommendation semantics.
  // ignore: unused_element
  String _confidenceLabel(BuildContext context) {
    final reliability = report.honesty.reliability;
    if (reliability == DataReliability.strong) {
      return context.strings.text('High');
    }
    if (reliability == DataReliability.useful) {
      return context.strings.text('Moderate');
    }
    if (reliability == DataReliability.emerging) {
      return context.strings.text('Low');
    }
    return context.strings.text('Insufficient data');
  }
}

class _FollowDayCard extends StatelessWidget {
  const _FollowDayCard({
    super.key,
    required this.icon,
    required this.compactAccent,
    required this.label,
    required this.recorded,
    required this.recordedText,
    required this.missingText,
    this.onTap,
    this.compact = false,
    this.largeText = false,
    this.value,
  });

  final IconData icon;
  final Color compactAccent;
  final String label;
  final bool recorded;
  final String recordedText;
  final String missingText;
  final VoidCallback? onTap;
  final bool compact;
  final bool largeText;
  final String? value;

  TextStyle? _compactLabelStyle(BuildContext context) => Theme.of(
    context,
  ).textTheme.labelSmall?.copyWith(fontSize: 12, fontWeight: FontWeight.w700);

  TextStyle? _compactValueStyle(BuildContext context) => Theme.of(
    context,
  ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800, fontSize: 14);

  double largeTextMinimumWidth(BuildContext context) {
    final painter = TextPainter(textScaler: MediaQuery.textScalerOf(context));
    try {
      painter
        ..text = TextSpan(text: label, style: _compactLabelStyle(context))
        ..textDirection = Directionality.of(context)
        ..layout();
      var width = math.max(30.0, painter.width);
      if (value != null) {
        painter
          ..text = TextSpan(text: value, style: _compactValueStyle(context))
          ..textDirection = TextDirection.ltr
          ..layout();
        width = math.max(width, painter.width);
      }
      return width.ceilToDouble() + 16;
    } finally {
      painter.dispose();
    }
  }

  Widget _buildCompact(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final accent = dark
        ? Color.alphaBlend(Colors.white.withValues(alpha: .30), compactAccent)
        : compactAccent;
    final radius = BorderRadius.circular(PremiumDesignTokens.radiusLg);
    final highContrast = MediaQuery.highContrastOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final rowHeight = (scaler.scale(12) + scaler.scale(14)) * 1.2 + 16;
    final leadingIcon = BilNavigationFeedback(
      child: Icon(icon, size: 18, color: accent),
    );
    final status = Icon(
      recorded ? Icons.check_circle_rounded : Icons.circle_outlined,
      key: const Key('dashboard-fitness-action-status'),
      size: 12,
      color: recorded
          ? (dark ? const Color(0xFF63DCC0) : const Color(0xFF168067))
          : scheme.onSurfaceVariant.withValues(alpha: .76),
    );
    final reading = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: largeText
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          textAlign: largeText ? TextAlign.center : null,
          style: _compactLabelStyle(context),
        ),
        if (value != null)
          Text(
            value!,
            textDirection: TextDirection.ltr,
            textAlign: largeText ? TextAlign.center : null,
            style: _compactValueStyle(context),
          ),
      ],
    );
    return Semantics(
      label: '$label. ${recorded ? recordedText : missingText}',
      value: value,
      button: onTap != null,
      child: Material(
        color: scheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: highContrast
                ? scheme.onSurfaceVariant
                : PremiumDesignTokens.cardBorderColor(theme.brightness),
            width: highContrast
                ? PremiumDesignTokens.dashboardCardHighContrastBorderWidth
                : PremiumDesignTokens.dashboardCardBorderWidth,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: largeText
                    ? 48
                    : math.max(48.0, rowHeight.ceilToDouble()),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  PositionedDirectional(
                    start: largeText ? 5 : 8,
                    top: 8,
                    bottom: 8,
                    width: 3,
                    child: DecoratedBox(
                      key: const Key('dashboard-fitness-action-accent'),
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      largeText ? 8 : 20,
                      8,
                      8,
                      8,
                    ),
                    child: largeText
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              leadingIcon,
                              const SizedBox(height: 4),
                              reading,
                            ],
                          )
                        : Row(
                            children: [
                              leadingIcon,
                              const SizedBox(width: 7),
                              Expanded(child: reading),
                              const SizedBox(width: 7),
                              status,
                            ],
                          ),
                  ),
                  if (largeText)
                    PositionedDirectional(end: 8, top: 8, child: status),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (compact) return _buildCompact(context);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: '$label. ${recorded ? recordedText : missingText}',
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(PremiumDesignTokens.radiusMd),
        child: PremiumSurface(
          emphasized: recorded,
          dashboardGlass: true,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.primary.withValues(alpha: .13),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: .28),
                  ),
                ),
                child: BilNavigationFeedback(
                  child: Icon(icon, color: scheme.primary),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 5),
              Icon(
                recorded ? Icons.check_circle_rounded : Icons.cancel_rounded,
                size: 22,
                color: recorded
                    ? const Color(0xFF24B989)
                    : const Color(0xFFE05A67),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LabeledInsight extends StatelessWidget {
  const _LabeledInsight({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        label,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.15,
        ),
      ),
      const SizedBox(height: PremiumDesignTokens.spaceXs),
      Text(
        value,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurface,
          height: 1.48,
        ),
      ),
    ],
  );
}

// ignore: unused_element
class _InsightGrid extends StatelessWidget {
  const _InsightGrid({required this.insights});

  final List<(String, String)> insights;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 1050
            ? 3
            : constraints.maxWidth >= 620
            ? 2
            : 1;
        final gap = PremiumDesignTokens.spaceSm;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final insight in insights)
              SizedBox(
                width: width,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 108),
                  padding: const EdgeInsets.all(PremiumDesignTokens.spaceSm),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest
                        .withValues(alpha: .36),
                    borderRadius: BorderRadius.circular(
                      PremiumDesignTokens.radiusMd,
                    ),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: _LabeledInsight(label: insight.$1, value: insight.$2),
                ),
              ),
          ],
        );
      },
    );
  }
}

// ignore: unused_element
class _Status extends StatelessWidget {
  const _Status({required this.label, required this.recorded});
  final String label;
  final bool recorded;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Chip(
      backgroundColor: scheme.surfaceContainerHighest.withValues(alpha: .68),
      side: BorderSide(
        color: recorded ? const Color(0xFF42D9E9) : const Color(0xFF91A7B4),
        width: 1.2,
      ),
      avatar: Icon(
        recorded ? Icons.check_circle : Icons.circle_outlined,
        size: 18,
        color: recorded ? scheme.primary : scheme.onSurfaceVariant,
      ),
      label: Text(
        '$label · ${context.strings.text(recorded ? 'recorded' : 'missing')}',
        style: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w700),
      ),
    );
  }
}

// ignore: unused_element
ThemeData _dashboardSurfaceTheme(BuildContext context) {
  final base = Theme.of(context);
  final dark = base.brightness == Brightness.dark;
  final textTheme = base.textTheme.apply(
    bodyColor: base.colorScheme.onSurface,
    displayColor: base.colorScheme.onSurface,
  );

  return base.copyWith(
    textTheme: textTheme,
    dividerColor: base.colorScheme.outlineVariant,
    colorScheme: base.colorScheme.copyWith(
      surface: dark ? const Color(0xFF0A1724) : const Color(0xFFEAF2F3),
      onSurface: base.colorScheme.onSurface,
      primary: dark ? const Color(0xFF35D2E5) : const Color(0xFF087F91),
      onPrimary: dark ? const Color(0xFF001318) : Colors.white,
    ),
  );
}
