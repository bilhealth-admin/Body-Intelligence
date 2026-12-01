import 'package:flutter/material.dart';

/// Illustrates a BIL disclosure without imitating a system permission prompt.
class BilPermissionContent extends StatelessWidget {
  const BilPermissionContent({
    super.key,
    required this.icon,
    required this.child,
  });

  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final highContrast = MediaQuery.highContrastOf(context);
    final ink = highContrast
        ? colors.onSurface
        : (dark ? const Color(0xFFB7DCFF) : const Color(0xFF155483));
    final edge = highContrast
        ? colors.onSurface
        : (dark ? const Color(0xFF537A9B) : const Color(0xFFAACCE8));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Container(
            height: 66,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: highContrast ? colors.surface : null,
              gradient: highContrast
                  ? null
                  : LinearGradient(
                      begin: AlignmentDirectional.centerStart,
                      end: AlignmentDirectional.centerEnd,
                      colors: dark
                          ? const [Color(0xFF234464), Color(0xFF172C43)]
                          : const [Color(0xFFE5F4FF), Color(0xFFD5E8F9)],
                    ),
              borderRadius: BorderRadius.circular(17),
              border: Border.all(color: edge),
            ),
            child: Stack(
              children: [
                if (!highContrast)
                  for (final size in [76.0, 112.0, 148.0])
                    PositionedDirectional(
                      end: 48 - size / 2,
                      top: 32 - size / 2,
                      width: size,
                      height: size,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: edge.withValues(alpha: .6)),
                        ),
                      ),
                    ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 12),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: highContrast
                            ? colors.surface
                            : (dark ? const Color(0xFF274E70) : Colors.white),
                        shape: BoxShape.circle,
                        border: Border.all(color: edge),
                      ),
                      child: SizedBox.square(
                        dimension: 44,
                        child: Icon(icon, size: 24, color: ink),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        child,
      ],
    );
  }
}
