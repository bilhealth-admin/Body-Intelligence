part of 'daily_log_summary_widgets.dart';

class DailyLogCalorieMacroRing extends ConsumerWidget {
  const DailyLogCalorieMacroRing({
    super.key,
    required this.calories,
    required this.calorieGoal,
    required this.carbs,
    required this.fat,
    required this.protein,
    this.dimension = 126,
    this.mealDetailStyle = false,
    this.showGoal = true,
  });

  final double? calories;
  final double? calorieGoal;
  final double? carbs;
  final double? fat;
  final double? protein;
  final double dimension;
  final bool mealDetailStyle;
  final bool showGoal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(verifiedSubscriptionAccessProvider).asData?.value;
    final macrosAllowed =
        state?.authority == EntitlementAuthority.verifiedServer &&
        state!.grants(CommerceEntitlement.advancedIntelligence);
    return Semantics(
      label: calories == null
          ? '${_summaryText(context, 'calories')}: ${context.strings.text('Unavailable')}'
          : '${calories!.round()} ${_summaryText(context, 'kcal')}${!showGoal || calorieGoal == null ? '' : ' / ${calorieGoal!.round()}'}',
      child: SizedBox.square(
        dimension: dimension,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size.square(dimension),
              painter: _MacroRingPainter(
                carbs: macrosAllowed ? carbs : null,
                fat: macrosAllowed ? fat : null,
                protein: macrosAllowed ? protein : null,
                track: Theme.of(context).colorScheme.surfaceContainerHighest,
                colors: mealDetailStyle
                    ? DailyMealMacroPalette.forBrightness(
                        Theme.of(context).brightness,
                      )
                    : const [
                        Color(0xFF0A8F88),
                        Color(0xFF6F1096),
                        Color(0xFFFFAB32),
                      ],
                brightness: Theme.of(context).brightness,
              ),
            ),
            Padding(
              padding: EdgeInsets.all(dimension * 0.17),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      calories?.round().toString() ?? '—',
                      textDirection: TextDirection.ltr,
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(
                            fontWeight: FontWeight.w900,
                            letterSpacing: -1,
                          ),
                    ),
                    Text(
                      _summaryText(context, 'kcal'),
                      textDirection: TextDirection.ltr,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (showGoal && calorieGoal != null)
                      Text(
                        '/ ${calorieGoal!.round()}',
                        textDirection: TextDirection.ltr,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MacroRingPainter extends CustomPainter {
  const _MacroRingPainter({
    required this.carbs,
    required this.fat,
    required this.protein,
    required this.track,
    required this.colors,
    required this.brightness,
  });

  final double? carbs;
  final double? fat;
  final double? protein;
  final Color track;
  final List<Color> colors;
  final Brightness brightness;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - 12) / 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.butt;
    canvas.drawCircle(center, radius, paint..color = track);
    final shares = macroEnergyShares(carbs: carbs, fat: fat, protein: protein);
    if (shares == null) return;
    final proportions = [shares.carbs, shares.fat, shares.protein];
    var start = -1.5707963267948966;
    for (var i = 0; i < proportions.length; i++) {
      final sweep = 6.283185307179586 * proportions[i];
      BilStripedProgressPaint.arc(
        canvas,
        Rect.fromCircle(center: center, radius: radius),
        start,
        sweep,
        12,
        BilProgressPalette.resolve(colors[i], brightness),
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _MacroRingPainter oldDelegate) =>
      carbs != oldDelegate.carbs ||
      fat != oldDelegate.fat ||
      protein != oldDelegate.protein ||
      track != oldDelegate.track ||
      colors != oldDelegate.colors ||
      brightness != oldDelegate.brightness;
}
