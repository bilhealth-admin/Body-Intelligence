import 'package:flutter/material.dart';

import '../../../app/theme/bil_navigation_press_style.dart';
import '../../../shared/widgets/bil_crystal_arrow.dart';

/// A smaller visual affordance for the Diary; its enclosing control owns taps.
class DailyLogSecondaryArrow extends StatelessWidget {
  const DailyLogSecondaryArrow({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    final alpha = IconTheme.of(context).color?.a ?? 1.0;
    return IconTheme.merge(
      data: IconThemeData(size: 18, color: ink.withValues(alpha: alpha)),
      child: BilCrystalArrow(extent: 32, reserveSpace: true, child: child),
    );
  }
}

Widget dailyLogSecondaryBackButton({Key? key, VoidCallback? onPressed}) {
  return ActionIconTheme(
    data: const ActionIconThemeData(
      backButtonIconBuilder: BilNavigationPressStyle.backIcon,
    ),
    child: BackButton(
      key: key,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(48),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      onPressed: onPressed,
    ),
  );
}
