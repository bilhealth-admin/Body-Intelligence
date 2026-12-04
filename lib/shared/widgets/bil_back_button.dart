import 'package:flutter/material.dart';

import '../../app/theme/bil_navigation_press_style.dart';
import 'bil_crystal_arrow.dart';

/// The Settings back control, with the destination owning the return action.
Widget bilBackButton(
  BuildContext context, {
  required VoidCallback? onPressed,
  Key? key,
  String? tooltip,
  double touchSize = 48,
}) => IconButton.filled(
  key: key,
  tooltip: tooltip ?? MaterialLocalizations.of(context).backButtonTooltip,
  style: BilNavigationPressStyle.crystalButton(
    context,
  ).copyWith(minimumSize: WidgetStatePropertyAll(Size.square(touchSize))),
  onPressed: onPressed,
  icon: const BilCrystalArrow(
    extent: BilCrystalArrow.backDiameter,
    child: ActionIconTheme(
      data: ActionIconThemeData(
        backButtonIconBuilder: BilNavigationPressStyle.backGlyph,
      ),
      child: BackButtonIcon(),
    ),
  ),
);
