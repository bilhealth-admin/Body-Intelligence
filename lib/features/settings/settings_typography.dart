import 'package:flutter/cupertino.dart';

/// The authored BIL Settings roles are also used by the More destination.
/// Keep the native family, weight, tracking and color supplied by Settings.
abstract final class BilSettingsTypography {
  static TextStyle row(BuildContext context, {bool danger = false}) {
    final style = CupertinoTheme.of(context).textTheme.textStyle;
    final resolved = danger
        ? style.copyWith(color: CupertinoColors.systemRed.resolveFrom(context))
        : style;
    // Material ListTile must not fill unspecified Cupertino role properties
    // from its own typography. CupertinoListTile already uses this role alone.
    return resolved.copyWith(inherit: false);
  }

  static TextStyle sectionHeading(BuildContext context) => row(context).merge(
    TextStyle(
      color: CupertinoColors.label.resolveFrom(context).withValues(alpha: .82),
      fontSize: 13,
      fontWeight: FontWeight.w600,
    ),
  );

  static TextStyle pageTitle(BuildContext context) => CupertinoTheme.of(context)
      .textTheme
      .navTitleTextStyle
      .copyWith(inherit: false, fontWeight: FontWeight.w700);
}
