part of 'community_hub_page.dart';

class _CommunityPostAuthorHeader extends StatelessWidget {
  const _CommunityPostAuthorHeader({
    required this.post,
    required this.currentUserId,
    required this.enabled,
    required this.menu,
    this.membershipTier,
    this.follow,
    this.ownerIsCurrent,
    this.onAuthorProfileReturned,
    this.detail = false,
  });

  final CommunityPost post;
  final String currentUserId;
  final bool enabled;
  final Widget menu;
  final String? membershipTier;
  final Widget? follow;
  final ValueGetter<bool>? ownerIsCurrent;
  final VoidCallback? onAuthorProfileReturned;
  final bool detail;

  Future<void> _openAuthor(BuildContext context) async {
    if (!enabled || !(ownerIsCurrent?.call() ?? true)) return;
    final id = post.authorId.trim();
    if (id.isEmpty) return;
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    final path = id == currentUserId
        ? '/community/profile'
        : '/community/profile/${Uri.encodeComponent(id)}';
    await router.push<void>(path);
    if (context.mounted && (ownerIsCurrent?.call() ?? true)) {
      onAuthorProfileReturned?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final author =
        post.authorName ??
        (post.authorId == currentUserId
            ? communityText(context, 'You', 'أنت')
            : communityText(context, 'BIL member', 'عضو BIL'));
    final theme = Theme.of(context);
    final canOpen = enabled && post.authorId.trim().isNotEmpty;
    final hint = communityText(context, 'Open profile', 'فتح الملف الشخصي');
    final radius = detail ? 21.0 : 18.0;
    return Row(
      key: ValueKey('community-post-author-header-${post.id}'),
      children: [
        Tooltip(
          message: '$hint · $author',
          child: InkWell(
            key: ValueKey('community-post-author-avatar-${post.id}'),
            customBorder: const CircleBorder(),
            onTap: canOpen ? () => unawaited(_openAuthor(context)) : null,
            child: SizedBox.square(
              dimension: 44,
              child: Center(
                child: BilAccountAvatar(
                  radius: radius,
                  networkUrl: post.authorAvatarUrl,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: InkWell(
                          key: ValueKey(
                            'community-post-author-name-${post.id}',
                          ),
                          borderRadius: BorderRadius.circular(6),
                          onTap: canOpen
                              ? () => unawaited(_openAuthor(context))
                              : null,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 44),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              widthFactor: 1,
                              child: _NaturalCommunityText(author),
                            ),
                          ),
                        ),
                      ),
                      if (membershipTier case final tier?) ...[
                        const SizedBox(width: 4),
                        _CommunityMembershipTierBadge(tier: tier),
                      ],
                    ],
                  ),
                  if (follow != null) follow!,
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(
                  textDirection: TextDirection.ltr,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      child: Tooltip(
                        message: MaterialLocalizations.of(
                          context,
                        ).formatShortDate(post.createdAt.toLocal()),
                        child: Text(
                          _communityPostAgeLabel(context, post.createdAt),
                          key: ValueKey('community-post-age-${post.id}'),
                          textAlign: TextAlign.left,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    if (post.locationLabel case final location?) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          location,
                          key: detail
                              ? const Key('community-post-detail-location')
                              : ValueKey('community-post-location-${post.id}'),
                          textAlign: TextAlign.right,
                          textDirection:
                              BilWrittenLanguageResolver.directionFor(
                                location,
                                fallback: Directionality.of(context),
                              ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 2),
        menu,
      ],
    );
  }
}

String _communityPostAgeLabel(BuildContext context, DateTime createdAt) {
  final age = communityPostAge(createdAt, DateTime.now());
  final locale = BilLocalePolicy.canonicalTag(Localizations.localeOf(context));
  final number = BilLocaleFormatter(
    locale,
  ).decimal(age.count, maximumFractionDigits: 0);
  if (age.unit == CommunityPostAgeUnit.today) {
    return communityText(context, 'Today', 'اليوم');
  }
  return '$number${communityPostAgeSuffix(age.unit, locale)}';
}
