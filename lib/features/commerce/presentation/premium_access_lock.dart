import 'package:flutter/material.dart';

/// Membership marker. The enclosing row owns any tap and access decision.
class PremiumAccessLock extends StatelessWidget {
  const PremiumAccessLock({
    super.key,
    required this.unlocked,
    this.dimension = 24,
    this.semanticLabel,
  });

  final bool unlocked;
  final double dimension;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: dimension,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: unlocked ? const Color(0xFFE8EDF3) : const Color(0xFFFFF0B7),
        border: Border.all(
          color: unlocked ? const Color(0xFF7B8A98) : const Color(0xFF9D6C14),
        ),
      ),
      child: Center(
        child: Icon(
          unlocked ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
          size: dimension * .63,
          color: unlocked ? const Color(0xFF354654) : const Color(0xFF614409),
          semanticLabel: semanticLabel,
        ),
      ),
    ),
  );
}
