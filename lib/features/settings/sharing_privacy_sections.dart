part of 'sharing_privacy_settings_page.dart';

class _PrivacySection extends StatelessWidget {
  const _PrivacySection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, bottom: 5),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          BilPearlMaterialCard(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            semanticContainer: false,
            child: Column(children: children),
          ),
        ],
      ),
    );
  }
}

class _PrivacyChevron extends StatelessWidget {
  const _PrivacyChevron();

  @override
  Widget build(BuildContext context) =>
      const BilNavigationFeedback(child: Icon(Icons.chevron_right_rounded));
}
