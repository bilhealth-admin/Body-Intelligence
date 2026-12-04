import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Brief feedback confined to the selected food row's trailing control.
class FoodLogInlineSaveCelebration extends StatelessWidget {
  const FoodLogInlineSaveCelebration({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final check = CircleAvatar(
      radius: 16,
      backgroundColor: colors.primary,
      foregroundColor: colors.onPrimary,
      child: const Icon(Icons.check_rounded, size: 20),
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      return SizedBox.square(dimension: 48, child: Center(child: check));
    }

    return SizedBox.square(
      dimension: 48,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        builder: (context, progress, child) => CustomPaint(
          painter: _SaveBurst(
            progress: progress,
            primary: colors.primary,
            accent: colors.tertiary,
          ),
          child: child,
        ),
        child: Center(child: check),
      ),
    );
  }
}

class _SaveBurst extends CustomPainter {
  const _SaveBurst({
    required this.progress,
    required this.primary,
    required this.accent,
  });

  final double progress;
  final Color primary;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress >= 1) return;
    final center = size.center(Offset.zero);
    final visibility = (1 - progress) * 0.9;
    final ring = Paint()
      ..color = primary.withValues(alpha: visibility * 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawCircle(center, 17 + 5 * progress, ring);

    final dot = Paint();
    for (var i = 0; i < 6; i++) {
      final angle = i * math.pi / 3 - math.pi / 2;
      final distance = 17 + 5.5 * progress;
      final position =
          center + Offset(math.cos(angle), math.sin(angle)) * distance;
      dot.color = (i.isEven ? primary : accent).withValues(alpha: visibility);
      canvas.drawCircle(position, i.isEven ? 1.5 : 1.1, dot);
    }
  }

  @override
  bool shouldRepaint(_SaveBurst oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.primary != primary ||
      oldDelegate.accent != accent;
}
