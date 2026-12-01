import 'package:flutter/material.dart';

import '../../app/theme/bil_pearl_finish.dart';

/// Uses the app's existing pearl surface and typography for short decisions.
/// The title and body scroll together; actions remain reachable with a keyboard
/// or enlarged text. It changes presentation, never consent or save ownership.
class BilPearlAlertDialog extends StatelessWidget {
  const BilPearlAlertDialog({
    super.key,
    required this.title,
    required this.content,
    this.actions = const [],
    this.showScrollBar = false,
  });

  final Widget title;
  final Widget content;
  final List<Widget> actions;
  final bool showScrollBar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final disclosure = SingleChildScrollView(
      primary: showScrollBar ? true : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            namesRoute: true,
            child: DefaultTextStyle.merge(
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              child: title,
            ),
          ),
          const SizedBox(height: 16),
          DefaultTextStyle.merge(
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
            child: content,
          ),
        ],
      ),
    );
    return AlertDialog(
      elevation: 0,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      contentPadding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      content: SizedBox(
        width: 400,
        child: BilFrostedPanel(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: showScrollBar
                    ? Scrollbar(thumbVisibility: true, child: disclosure)
                    : disclosure,
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 18),
                OverflowBar(
                  alignment: MainAxisAlignment.end,
                  spacing: 8,
                  overflowSpacing: 8,
                  children: actions,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Gives two decisions equal space while respecting enlarged text and RTL.
class BilDialogDecisionActions extends StatelessWidget {
  const BilDialogDecisionActions({
    super.key,
    required this.secondaryAction,
    required this.primaryAction,
    this.stackVertically = false,
  });

  final Widget secondaryAction;
  final Widget primaryAction;
  final bool stackVertically;

  @override
  Widget build(BuildContext context) {
    if (stackVertically) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [secondaryAction, const SizedBox(height: 8), primaryAction],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: secondaryAction),
          const SizedBox(width: 8),
          Expanded(child: primaryAction),
        ],
      ),
    );
  }
}
